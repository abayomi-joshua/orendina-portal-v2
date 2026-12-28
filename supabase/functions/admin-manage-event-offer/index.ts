import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const id = cleanText(body.id, 60);
  const eventId = cleanText(body.event_id, 60);
  const opportunityId = cleanText(body.opportunity_id, 60);
  const optionName = cleanText(body.option_name, 120);
  const price = Number(body.price);
  const percentage = Number(body.purchase_percentage);
  const inventoryTotal = Number(body.inventory_total);
  const commissionRuleId = cleanText(body.commission_rule_id, 60) || null;
  if (!eventId || !opportunityId || optionName.length < 2 ||
      !Number.isFinite(price) || price <= 0 ||
      !Number.isFinite(percentage) || percentage <= 0 || percentage > 100 ||
      !Number.isInteger(inventoryTotal) || inventoryTotal < 0) {
    return json({ error: "Check the event, opportunity, option name, price, percentage and inventory" }, 400);
  }
  const { data: event } = await admin.db.from("events")
    .select("id,event_type").eq("id", eventId).maybeSingle();
  if (!event || event.event_type !== "property_sales") return json({ error: "Offers can only be attached to property sales events" }, 400);
  const { data: opportunity } = await admin.db.from("opportunities")
    .select("id").eq("id", opportunityId).eq("status", "Active").maybeSingle();
  if (!opportunity) return json({ error: "Select an active existing property opportunity" }, 400);
  if (commissionRuleId) {
    const { data: rule } = await admin.db.from("commission_rules")
      .select("id").eq("id", commissionRuleId).eq("is_active", true).maybeSingle();
    if (!rule) return json({ error: "Commission rule is not active" }, 400);
  }

  let inventorySold = 0;
  if (id) {
    const { data: existing } = await admin.db.from("event_property_offers")
      .select("event_id,opportunity_id,inventory_sold").eq("id", id).maybeSingle();
    if (!existing) return json({ error: "Offer not found" }, 404);
    inventorySold = Number(existing.inventory_sold);
    const { data: activeHolds } = await admin.db.from("event_inventory_reservations")
      .select("quantity").eq("offer_id", id).eq("status", "held").gt("expires_at", new Date().toISOString());
    const held = (activeHolds ?? []).reduce((sum, row) => sum + Number(row.quantity), 0);
    if (inventoryTotal < inventorySold + held) {
      return json({ error: "Inventory total cannot be lower than units already sold or currently reserved" }, 409);
    }
    if ((inventorySold > 0 || held > 0) &&
        (existing.event_id !== eventId || existing.opportunity_id !== opportunityId)) {
      return json({ error: "An offer with sales or active reservations cannot be moved to another event or property" }, 409);
    }
  }
  const patch = {
    event_id: eventId, opportunity_id: opportunityId, option_name: optionName,
    price, purchase_percentage: percentage, inventory_total: inventoryTotal,
    commission_rule_id: commissionRuleId, terms: cleanText(body.terms, 5000) || null,
    is_active: body.is_active !== false,
  };
  const query = id
    ? admin.db.from("event_property_offers").update(patch).eq("id", id)
    : admin.db.from("event_property_offers").insert(patch);
  const { data, error } = await query.select("id,event_id,opportunity_id,option_name,price,purchase_percentage,inventory_total,inventory_sold,is_active").single();
  if (error) {
    console.error("event offer save failed", error.message);
    return json({ error: "Offer could not be saved. Check that the event option is unique." }, 409);
  }
  return json({ offer: data }, id ? 200 : 201);
});
