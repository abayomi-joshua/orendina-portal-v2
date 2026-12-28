import { adminClient, authenticatedUser, json, preflight, cleanText, validEmail, normalizePhone } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Sign in before purchasing an event allocation" }, 401);
  const idempotencyKey = req.headers.get("x-idempotency-key") ?? "";
  if (idempotencyKey.length < 12 || idempotencyKey.length > 128) {
    return json({ error: "A valid X-Idempotency-Key header is required" }, 400);
  }
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const offerId = cleanText(body.offer_id, 60);
  const registrationId = cleanText(body.registration_id, 60);
  const buyerName = cleanText(body.buyer_name, 120);
  const buyerEmail = cleanText(body.buyer_email, 254).toLowerCase();
  const buyerPhone = cleanText(body.buyer_phone, 40);
  const phoneDigits = normalizePhone(buyerPhone);
  const quantity = Number(body.quantity ?? 1);
  if (!offerId || !registrationId || buyerName.length < 2 ||
      phoneDigits.length < 10 || phoneDigits.length > 15 ||
      !Number.isInteger(quantity) || quantity < 1 || quantity > 10) {
    return json({ error: "Check the offer, registration, buyer details and quantity" }, 400);
  }
  if (!validEmail(buyerEmail)) return json({ error: "A valid buyer email is required for payment" }, 400);

  const paystackKey = Deno.env.get("PAYSTACK_SECRET_KEY") ?? "";
  const callbackUrl = Deno.env.get("PAYSTACK_CALLBACK_URL") ?? "";
  if (!paystackKey || !callbackUrl) return json({ error: "Event checkout is not configured yet" }, 503);

  const db = adminClient();
  const { data: offer, error: offerError } = await db.from("event_property_offers")
    .select("id,event_id,price,purchase_percentage,is_active")
    .eq("id", offerId).eq("is_active", true).maybeSingle();
  if (offerError || !offer) return json({ error: "This event option is unavailable" }, 404);
  const { data: registration, error: regError } = await db.from("event_registrations")
    .select("id,event_id,user_id,status,buyer_name,buyer_email,buyer_phone")
    .eq("id", registrationId).eq("event_id", offer.event_id).eq("status", "registered").maybeSingle();
  if (regError || !registration) return json({ error: "Register for this event before checkout" }, 400);
  if (registration.user_id !== auth.user.id) return json({ error: "This registration belongs to another account" }, 403);
  if (normalizePhone(registration.buyer_phone) !== phoneDigits ||
      registration.buyer_email?.toLowerCase() !== buyerEmail ||
      registration.buyer_name?.trim().toLowerCase() !== buyerName.toLowerCase()) {
    return json({ error: "The checkout details must match the event registration" }, 403);
  }



  const { data: reservationId, error: reserveError } = await db.rpc("reserve_event_inventory", {
    p_offer_id: offerId,
    p_registration_id: registrationId,
    p_quantity: quantity,
    p_idempotency_key: idempotencyKey,
    p_ttl_seconds: 600,
  });
  if (reserveError || !reservationId) {
    return json({ error: reserveError?.message ?? "Inventory could not be reserved" }, 409);
  }

  const { data: priorOrder } = await db.from("event_orders")
    .select("id,amount,currency,payment_status,paystack_reference,checkout_url")
    .eq("reservation_id", reservationId).maybeSingle();
  if (priorOrder) {
    if (priorOrder.payment_status === "pending" && priorOrder.checkout_url) {
      return json({ order: priorOrder, authorization_url: priorOrder.checkout_url,
        reference: priorOrder.paystack_reference, reservation_expires_in_seconds: 600 });
    }
    return json({ error: "A checkout already exists for this reservation. Use a new checkout request after the current one expires or is cancelled." }, 409);
  }

  const amountNaira = Number(offer.price) * quantity;
  const amountKobo = Math.round(amountNaira * 100);
  if (!Number.isSafeInteger(amountKobo) || amountKobo <= 0) return json({ error: "Invalid offer price" }, 400);
  const reference = `ORDE-${crypto.randomUUID().replaceAll("-", "").slice(0, 24)}`;
  const { data: order, error: orderError } = await db.from("event_orders").insert({
    event_id: offer.event_id,
    offer_id: offerId,
    registration_id: registrationId,
    reservation_id: reservationId,
    user_id: auth.user.id,
    buyer_name: registration.buyer_name,
    buyer_email: registration.buyer_email,
    buyer_phone: registration.buyer_phone,
    amount: amountNaira,
    currency: "NGN",
    payment_status: "pending",
    paystack_reference: reference,
  }).select("id,amount,currency,payment_status").single();
  if (orderError) {
    console.error("event order insert failed", orderError.message);
    const { data: concurrentOrder } = await db.from("event_orders")
      .select("id,amount,currency,payment_status,paystack_reference,checkout_url")
      .eq("reservation_id", reservationId).maybeSingle();
    if (concurrentOrder) {
      if (concurrentOrder.checkout_url && concurrentOrder.payment_status === "pending") {
        return json({ order: concurrentOrder, authorization_url: concurrentOrder.checkout_url,
          reference: concurrentOrder.paystack_reference, reservation_expires_in_seconds: 600 });
      }
      return json({ error: "Checkout is already being initialized. Retry shortly." }, 409);
    }
    await db.from("event_inventory_reservations").update({ status: "released" }).eq("id", reservationId).eq("status", "held");
    return json({ error: "Checkout could not be recorded. Please try again." }, 500);
  }

  const initResponse = await fetch("https://api.paystack.co/transaction/initialize", {
    method: "POST",
    headers: { Authorization: `Bearer ${paystackKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      email: buyerEmail,
      amount: amountKobo,
      currency: "NGN",
      reference,
      callback_url: callbackUrl,
      metadata: { order_id: order.id, event_id: offer.event_id, offer_id: offerId, registration_id: registrationId, reservation_id: reservationId },
    }),
  });
  const init = await initResponse.json().catch(() => null);
  if (!initResponse.ok || !init?.status || !init?.data?.authorization_url) {
    console.error("Paystack initialization failed", init?.message ?? initResponse.status);
    await db.from("event_orders").update({ payment_status: "failed" }).eq("id", order.id);
    await db.from("event_inventory_reservations").update({ status: "released" }).eq("id", reservationId).eq("status", "held");
    return json({ error: "Payment could not be initialized. Please try again." }, 502);
  }

  const { error: checkoutUrlError } = await db.from("event_orders")
    .update({ checkout_url: init.data.authorization_url }).eq("id", order.id);
  if (checkoutUrlError) {
    console.error("could not save Paystack checkout URL", checkoutUrlError.message);
    return json({ error: "Checkout was initialized but could not be saved. Contact support with reference " + reference }, 500);
  }
  return json({
    order,
    authorization_url: init.data.authorization_url,
    reference,
    reservation_expires_in_seconds: 600,
  }, 201);
});
