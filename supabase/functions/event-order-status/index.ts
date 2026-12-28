import { adminClient, json, preflight, cleanText, normalizePhone } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const reference = cleanText(body.reference, 80);
  const phone = normalizePhone(body.buyer_phone);
  if (!reference || phone.length < 10 || phone.length > 15) {
    return json({ error: "Enter the payment reference and buyer phone number" }, 400);
  }
  const db = adminClient();
  const { data: order, error } = await db.from("event_orders")
    .select("id,amount,currency,payment_status,paystack_reference,buyer_phone")
    .eq("paystack_reference", reference).maybeSingle();
  if (error || !order || normalizePhone(order.buyer_phone) !== phone) {
    return json({ error: "Order not found. Check the reference and phone number." }, 404);
  }
  const { data: allocation } = await db.from("event_allocations")
    .select("allocation_reference,purchase_percentage,quantity")
    .eq("order_id", order.id).maybeSingle();
  return json({
    reference: order.paystack_reference,
    payment_status: order.payment_status,
    amount: order.amount,
    currency: order.currency,
    allocation: allocation ?? null,
  });
});
