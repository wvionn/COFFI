// @ts-nocheck -- Runs on Supabase Edge Functions (Deno runtime)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  corsHeaders,
  dispatchInvoiceEmailViaResend,
  InvoiceItemPayload,
} from "../_shared/invoice_email.ts";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const body = await req.json();
    const toEmail = String(body?.to_email || "").trim().toLowerCase();
    const orderId = body?.order_id ? String(body.order_id).trim() : "";
    const paymentStatus =
      body?.payment_status === undefined || body?.payment_status === null
        ? "paid"
        : String(body.payment_status).trim().toLowerCase();

    if (!toEmail || !toEmail.includes("@")) {
      return new Response(
        JSON.stringify({ sent: false, message: "Alamat email tidak valid." }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const items: InvoiceItemPayload[] = Array.isArray(body?.items)
      ? body.items.map((it: Record<string, unknown>) => ({
          product_name: String(it.product_name || "Menu COFFI"),
          quantity: Number(it.quantity) || 1,
          unit_price: Number(it.unit_price) || 0,
          subtotal: Number(it.subtotal) || 0,
          notes: it.notes ? String(it.notes) : null,
        }))
      : [];

    const result = await dispatchInvoiceEmailViaResend({
      toEmail,
      outletName: String(body?.outlet_name || "COFFI Bekasi"),
      outletAddress: body?.outlet_address
        ? String(body.outlet_address)
        : "Modern Cafe POS & Self-Order",
      invoiceNumber: String(body?.invoice_number || "-"),
      queueNumber: String(body?.queue_number || "#01"),
      customerName: String(body?.customer_name || "Pelanggan"),
      orderType: String(body?.order_type || "dine_in"),
      paymentMethod: String(body?.payment_method || "qris"),
      paymentStatus,
      createdAtIso: String(body?.created_at || new Date().toISOString()),
      subtotalAmount: Number(body?.subtotal_amount || 0),
      taxLabel: String(body?.tax_label || "Pajak"),
      taxAmount: Number(body?.tax_amount || 0),
      totalAmount: Number(body?.total_amount || 0),
      orderNotes: body?.order_notes ? String(body.order_notes) : null,
      items,
    });

    // Record invoice_emailed_at ONLY for settled/paid (LUNAS) invoices.
    if (result.sent && orderId && paymentStatus === "paid") {
      try {
        const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
        const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
        if (supabaseUrl && serviceRoleKey) {
          const supabase = createClient(supabaseUrl, serviceRoleKey);
          await supabase
            .from("payments")
            .update({ invoice_emailed_at: new Date().toISOString() })
            .eq("order_id", orderId);
        }
      } catch (dbErr) {
        console.warn("Notice: could not update invoice_emailed_at:", dbErr);
      }
    }

    return new Response(JSON.stringify(result), {
      status: result.sent ? 200 : 400,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err) {
    console.error("send-invoice-email fatal error:", err);
    return new Response(
      JSON.stringify({
        sent: false,
        message: err instanceof Error ? err.message : String(err),
      }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
