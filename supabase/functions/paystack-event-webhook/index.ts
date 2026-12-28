import { adminClient, json } from "../_shared/http.ts";

async function hmacSha512(secret: string, body: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-512" }, false, ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body));
  return [...new Uint8Array(signature)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const secret = Deno.env.get("PAYSTACK_SECRET_KEY") ?? "";
  if (!secret) return json({ error: "Webhook is not configured" }, 503);
  const rawBody = await req.text();
  const supplied = req.headers.get("x-paystack-signature") ?? "";
  const expected = await hmacSha512(secret, rawBody);
  if (!supplied || !constantTimeEqual(supplied.toLowerCase(), expected)) {
    return json({ error: "Invalid webhook signature" }, 401);
  }

  let event: Record<string, unknown>;
  try { event = JSON.parse(rawBody); } catch { return json({ error: "Invalid JSON" }, 400); }
  if (event.event !== "charge.success") return json({ received: true, ignored: true });

  const payload = event.data as Record<string, unknown> | undefined;
  const reference = typeof payload?.reference === "string" ? payload.reference : "";
  if (!reference) return json({ error: "Missing transaction reference" }, 400);

  const verifyResponse = await fetch(`https://api.paystack.co/transaction/verify/${encodeURIComponent(reference)}`, {
    headers: { Authorization: `Bearer ${secret}` },
  });
  const verified = await verifyResponse.json().catch(() => null);
  if (!verifyResponse.ok || !verified?.status || verified?.data?.status !== "success") {
    return json({ error: "Paystack transaction could not be independently verified" }, 400);
  }

  const db = adminClient();
  const { data: order, error: orderError } = await db.from("event_orders")
    .select("id,amount,currency,payment_status,paystack_reference")
    .eq("paystack_reference", reference).maybeSingle();
  if (orderError || !order) return json({ error: "Order not found for this reference" }, 404);

  const paidKobo = Number(verified.data.amount);
  const expectedKobo = Math.round(Number(order.amount) * 100);
  if (verified.data.currency !== order.currency || paidKobo !== expectedKobo) {
    console.error("Paystack amount/currency mismatch", { reference, paidKobo, expectedKobo, currency: verified.data.currency });
    return json({ error: "Verified payment does not match the order amount or currency" }, 409);
  }

  const { data: result, error } = await db.rpc("confirm_event_order_payment", {
    p_order_id: order.id,
    p_paystack_reference: reference,
  });
  if (error) {
    console.error("payment confirmation RPC failed", error.message);
    return json({ error: "Payment received but order needs manual reconciliation" }, 500);
  }
  if (result === "manual_review") {
    return json({ received: true, status: "manual_review" }, 200);
  }
  return json({ received: true, status: result });
});
