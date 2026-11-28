---
name: payment-gateway
description: Payment integration patterns for Stripe, webhooks, subscriptions, and PCI compliance. Use for any payment processing feature including one-time payments, subscriptions, refunds, and marketplace payments.
---

# Payment Gateway — Production Skill

## Stripe Integration (Recommended)

### Setup

```bash
npm install stripe @stripe/stripe-js @stripe/react-stripe-js

# Environment variables
STRIPE_SECRET_KEY=sk_live_...          # Server only — never expose
STRIPE_PUBLISHABLE_KEY=pk_live_...    # Safe for client
STRIPE_WEBHOOK_SECRET=whsec_...       # For webhook verification
```

### Server-Side: Payment Intent

```typescript
// lib/stripe.ts
import Stripe from 'stripe'
export const stripe = new Stripe(process.env.STRIPE_SECRET_KEY!, {
  apiVersion: '2024-12-18.acacia',
  typescript: true,
})

// app/api/payments/create-intent/route.ts
import { NextRequest, NextResponse } from 'next/server'
import { stripe } from '@/lib/stripe'
import { auth } from '@/lib/auth'
import { db } from '@/lib/db'

export async function POST(req: NextRequest) {
  const session = await auth()
  if (!session) return NextResponse.json({ error: 'Unauthorized' }, { status: 401 })

  const { amount, currency = 'usd', metadata = {} } = await req.json()

  // Validate amount server-side (never trust client amount)
  if (amount < 50 || amount > 99999900) {
    return NextResponse.json({ error: 'Invalid amount' }, { status: 400 })
  }

  const paymentIntent = await stripe.paymentIntents.create({
    amount,          // In cents: 1000 = $10.00
    currency,
    customer: await getOrCreateCustomer(session.user.id),
    metadata: {
      userId: session.user.id,
      ...metadata,
    },
    automatic_payment_methods: { enabled: true },
  })

  return NextResponse.json({ clientSecret: paymentIntent.client_secret })
}

async function getOrCreateCustomer(userId: string): Promise<string> {
  const user = await db.user.findUnique({ where: { id: userId } })
  if (user?.stripeCustomerId) return user.stripeCustomerId

  const customer = await stripe.customers.create({
    email: user!.email,
    metadata: { userId },
  })

  await db.user.update({
    where: { id: userId },
    data: { stripeCustomerId: customer.id },
  })

  return customer.id
}
```

### Client-Side: Payment Form

```tsx
// components/CheckoutForm.tsx
'use client'
import { useState } from 'react'
import { loadStripe } from '@stripe/stripe-js'
import { Elements, PaymentElement, useStripe, useElements } from '@stripe/react-stripe-js'

const stripePromise = loadStripe(process.env.NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY!)

function PaymentForm({ clientSecret }: { clientSecret: string }) {
  const stripe = useStripe()
  const elements = useElements()
  const [error, setError] = useState<string | null>(null)
  const [processing, setProcessing] = useState(false)

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault()
    if (!stripe || !elements) return

    setProcessing(true)
    const { error: submitError } = await stripe.confirmPayment({
      elements,
      confirmParams: {
        return_url: `${window.location.origin}/payment/success`,
      },
    })

    if (submitError) {
      setError(submitError.message ?? 'Payment failed')
      setProcessing(false)
    }
    // On success: Stripe redirects to return_url
  }

  return (
    <form onSubmit={handleSubmit}>
      <PaymentElement />
      {error && <p className="text-red-500">{error}</p>}
      <button type="submit" disabled={!stripe || processing}>
        {processing ? 'Processing...' : 'Pay Now'}
      </button>
    </form>
  )
}

export function CheckoutWrapper({ amount }: { amount: number }) {
  const [clientSecret, setClientSecret] = useState<string | null>(null)

  useEffect(() => {
    fetch('/api/payments/create-intent', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ amount }),
    })
      .then(r => r.json())
      .then(d => setClientSecret(d.clientSecret))
  }, [amount])

  if (!clientSecret) return <div>Loading...</div>

  return (
    <Elements stripe={stripePromise} options={{ clientSecret }}>
      <PaymentForm clientSecret={clientSecret} />
    </Elements>
  )
}
```

### Webhooks (Critical — Source of Truth)

```typescript
// app/api/webhooks/stripe/route.ts
import { headers } from 'next/headers'
import Stripe from 'stripe'
import { stripe } from '@/lib/stripe'
import { db } from '@/lib/db'

export async function POST(req: Request) {
  const body = await req.text()
  const sig = (await headers()).get('stripe-signature')!

  let event: Stripe.Event
  try {
    event = stripe.webhooks.constructEvent(body, sig, process.env.STRIPE_WEBHOOK_SECRET!)
  } catch (err) {
    console.error('Webhook signature verification failed:', err)
    return new Response('Invalid signature', { status: 400 })
  }

  // Idempotency: check if already processed
  const existingEvent = await db.webhookEvent.findUnique({ where: { stripeEventId: event.id } })
  if (existingEvent) return new Response('Already processed', { status: 200 })

  // Record event first (before processing — ensures we don't miss it)
  await db.webhookEvent.create({ data: { stripeEventId: event.id, type: event.type } })

  try {
    switch (event.type) {
      case 'payment_intent.succeeded': {
        const paymentIntent = event.data.object as Stripe.PaymentIntent
        await handlePaymentSuccess(paymentIntent)
        break
      }
      case 'payment_intent.payment_failed': {
        const paymentIntent = event.data.object as Stripe.PaymentIntent
        await handlePaymentFailure(paymentIntent)
        break
      }
      case 'customer.subscription.updated':
      case 'customer.subscription.deleted': {
        const subscription = event.data.object as Stripe.Subscription
        await syncSubscription(subscription)
        break
      }
      case 'invoice.payment_succeeded': {
        const invoice = event.data.object as Stripe.Invoice
        await handleInvoicePaid(invoice)
        break
      }
    }

    await db.webhookEvent.update({
      where: { stripeEventId: event.id },
      data: { processedAt: new Date() }
    })
  } catch (err) {
    console.error(`Error processing webhook ${event.type}:`, err)
    // Return 500 so Stripe retries
    return new Response('Processing failed', { status: 500 })
  }

  return new Response('OK', { status: 200 })
}

async function handlePaymentSuccess(pi: Stripe.PaymentIntent) {
  const order = await db.order.update({
    where: { paymentIntentId: pi.id },
    data: { status: 'paid', paidAt: new Date() }
  })
  // Send confirmation email, provision access, etc.
}
```

### Subscriptions

```typescript
// Create subscription with trial
const subscription = await stripe.subscriptions.create({
  customer: customerId,
  items: [{ price: 'price_1234' }],
  trial_period_days: 14,
  payment_behavior: 'default_incomplete',
  payment_settings: { save_default_payment_method: 'on_subscription' },
  expand: ['latest_invoice.payment_intent'],
})

const clientSecret = (subscription.latest_invoice as Stripe.Invoice)
  .payment_intent as Stripe.PaymentIntent

// Customer portal for self-service billing management
const portalSession = await stripe.billingPortal.sessions.create({
  customer: customerId,
  return_url: `${process.env.NEXT_PUBLIC_URL}/dashboard`,
})
return redirect(portalSession.url)

// Sync subscription to DB on webhook
async function syncSubscription(sub: Stripe.Subscription) {
  const customerId = sub.customer as string
  const user = await db.user.findFirst({ where: { stripeCustomerId: customerId } })
  if (!user) return

  await db.subscription.upsert({
    where: { stripeSubscriptionId: sub.id },
    create: {
      stripeSubscriptionId: sub.id,
      userId: user.id,
      status: sub.status,
      priceId: sub.items.data[0].price.id,
      currentPeriodEnd: new Date(sub.current_period_end * 1000),
      cancelAtPeriodEnd: sub.cancel_at_period_end,
    },
    update: {
      status: sub.status,
      currentPeriodEnd: new Date(sub.current_period_end * 1000),
      cancelAtPeriodEnd: sub.cancel_at_period_end,
    },
  })
}
```

### Refunds

```typescript
// Full refund
const refund = await stripe.refunds.create({
  payment_intent: paymentIntentId,
  reason: 'requested_by_customer',
})

// Partial refund
const refund = await stripe.refunds.create({
  payment_intent: paymentIntentId,
  amount: 500,  // $5.00 in cents
})
```

### Stripe Database Schema

```sql
-- Customers
ALTER TABLE users ADD COLUMN stripe_customer_id VARCHAR(255) UNIQUE;

-- Subscriptions
CREATE TABLE subscriptions (
    id                      BIGSERIAL PRIMARY KEY,
    user_id                 BIGINT NOT NULL REFERENCES users(id),
    stripe_subscription_id  VARCHAR(255) NOT NULL UNIQUE,
    stripe_price_id         VARCHAR(255) NOT NULL,
    status                  TEXT NOT NULL,  -- active, past_due, canceled, trialing
    current_period_end      TIMESTAMPTZ NOT NULL,
    cancel_at_period_end    BOOLEAN NOT NULL DEFAULT FALSE,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Orders/Payments
CREATE TABLE orders (
    id                  BIGSERIAL PRIMARY KEY,
    user_id             BIGINT NOT NULL REFERENCES users(id),
    payment_intent_id   VARCHAR(255) UNIQUE,
    amount              INTEGER NOT NULL,  -- cents
    currency            VARCHAR(3) NOT NULL DEFAULT 'usd',
    status              TEXT NOT NULL DEFAULT 'pending',  -- pending, paid, failed, refunded
    paid_at             TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Webhook events (for idempotency)
CREATE TABLE webhook_events (
    stripe_event_id VARCHAR(255) PRIMARY KEY,
    type            TEXT NOT NULL,
    processed_at    TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
```

## PCI Compliance

```
PCI DSS SAQ A (easiest) requirements when using Stripe Elements:
✓ Never let card data touch your servers
✓ Use Stripe.js / Stripe Elements on client
✓ HTTPS everywhere (TLS 1.2+)
✓ Stripe handles the rest for hosted fields

What NOT to do:
✗ Don't log card numbers, CVVs, or full PANs
✗ Don't store card data yourself
✗ Don't use unencrypted HTTP for any payment page
✗ Don't pass card data through your servers

Stripe webhook best practices:
✓ Always verify webhook signature
✓ Store events in DB for idempotency
✓ Use event-driven updates (not polling)
✓ Retry failed webhook processing
✓ Alert on repeated webhook failures
```

## Testing

```typescript
// Stripe test card numbers
// Success: 4242 4242 4242 4242
// Decline: 4000 0000 0000 0002
// 3D Secure required: 4000 0025 0000 3155
// Insufficient funds: 4000 0000 0000 9995
// Expiry: any future date, CVV: any 3 digits

// Test webhook locally
stripe listen --forward-to localhost:3000/api/webhooks/stripe

// Trigger test events
stripe trigger payment_intent.succeeded
stripe trigger customer.subscription.deleted
```

## Fees & Pricing Reference

```
Stripe standard fees (2025):
- Card payments: 2.9% + $0.30 per transaction
- International cards: +1.5%
- ACH transfers: 0.8%, max $5
- Stripe Billing (subscriptions): +0.5%
- Stripe Connect platform fee: 0.25% + $0.25 per transfer

Cost optimization:
- Negotiate custom pricing at $80k+/month volume
- Use ACH for large B2B payments
- Batch payouts to reduce transfer fees
- Optimize authorization rate (use Stripe Radar, retry with 3DS)
```
