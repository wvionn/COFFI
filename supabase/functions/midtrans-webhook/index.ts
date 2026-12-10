// @ts-nocheck -- Runs on Supabase Edge Functions (Deno runtime)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  corsHeaders,
  dispatchInvoiceEmailViaResend,
  InvoiceItemPayload,
} from "../_shared/invoice_email.ts";

async function sha512Hex(input: string): Promise<string> {
  const bytes = new TextEncoder().encode(input);
  const hashBuffer = await crypto.subtle.digest("SHA-512", bytes);
  return Array.from(new Uint8Array(hashBuffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function makeQueueNumber(
  invoiceNumber: string,
  explicitQueueNumber?: unknown,
): string {
  const explicitNum = Number(explicitQueueNumber);
  if (Number.isFinite(explicitNum) && explicitNum > 0) {
    return `#${String(Math.floor(explicitNum)).padStart(2, "0")}`;
  }
  const match = /(\d+)$/.exec((invoiceNumber || "").trim());
  if (match) {
    const num = parseInt(match[1], 10);
    if (!Number.isNaN(num) && num > 0) {
      return `#${String(num).padStart(2, "0")}`;
    }
  }
  return "#01";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const serverKey = (Deno.env.get("MIDTRANS_SERVER_KEY") || "").trim();
    if (!serverKey) {
      return new Response(
        JSON.stringify({ error: "MIDTRANS_SERVER_KEY belum dikonfigurasi." }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const payload = await req.json();
    const midtransOrderId = String(payload?.order_id || "");
    const statusCode = String(payload?.status_code || "");
    const grossAmount = String(payload?.gross_amount || "");
    const receivedSig = String(payload?.signature_key || "").toLowerCase();
    const txStatus = String(payload?.transaction_status || "").toLowerCase();
    const fraudStatus = String(payload?.fraud_status || "accept").toLowerCase();
    const transactionId = payload?.transaction_id
      ? String(payload.transaction_id)
      : null;

    // 1. Verify official Midtrans SHA-512 signature
    const expectedSig = await sha512Hex(
      `${midtransOrderId}${statusCode}${grossAmount}${serverKey}`,
    );
    if (!receivedSig || receivedSig !== expectedSig) {
      console.warn("Invalid Midtrans signature for order_id:", midtransOrderId);
      return new Response(
        JSON.stringify({ error: "Invalid Midtrans signature_key." }),
        { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    const supabase = createClient(supabaseUrl, serviceRoleKey);

    // 2. Locate payment record by midtrans_order_id or reference_number (safe against multiple rows)
    let paymentRow: Record<string, unknown> | null = null;
    const { data: byMidtransRows } = await supabase
      .from("payments")
      .select("*")
      .eq("midtrans_order_id", midtransOrderId)
      .limit(1);

    if (byMidtransRows && byMidtransRows.length > 0) {
      paymentRow = byMidtransRows[0];
    } else {
      const { data: byRefRows } = await supabase
        .from("payments")
        .select("*")
        .eq("reference_number", midtransOrderId)
        .limit(1);
      paymentRow = byRefRows?.[0] ?? null;
    }

    if (!paymentRow?.order_id) {
      console.warn("Payment not found for Midtrans order_id:", midtransOrderId);
      return new Response(
        JSON.stringify({ ok: true, notice: "Order tidak ditemukan di database." }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const orderId = String(paymentRow.order_id);
    const nowIso = new Date().toISOString();

    const { data: orderRow } = await supabase
      .from("orders")
      .select("*")
      .eq("id", orderId)
      .maybeSingle();

    const isPaid =
      txStatus === "settlement" ||
      (txStatus === "capture" && fraudStatus === "accept");
    const isFailed =
      txStatus === "expire" || txStatus === "cancel" || txStatus === "deny";
    const isRefunded =
      txStatus === "refund" || txStatus === "partial_refund" || txStatus === "chargeback";

    if (isPaid) {
      // 3. Verify settled gross_amount matches authoritative order total in DB
      const settledGross = Math.round(Number(grossAmount || 0));
      const expectedTotal = Math.round(
        Number(orderRow?.total_amount ?? paymentRow.amount_paid ?? 0),
      );
      if (expectedTotal > 0 && settledGross + 1 < expectedTotal) {
        console.error(
          `Midtrans gross_amount mismatch for order ${orderId}: settled=${settledGross}, expected=${expectedTotal}`,
        );
        return new Response(
          JSON.stringify({
            error: "Nominal pembayaran tidak sesuai dengan total tagihan.",
          }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      // Mark payment as paid
      const payUpdate: Record<string, unknown> = {
        payment_status: "paid",
        amount_paid: settledGross > 0 ? settledGross : expectedTotal,
        paid_at: nowIso,
        reference_number: midtransOrderId,
      };
      if (transactionId) payUpdate.midtrans_transaction_id = transactionId;

      const { error: payErr } = await supabase
        .from("payments")
        .update(payUpdate)
        .eq("order_id", orderId);
      if (payErr) {
        await supabase
          .from("payments")
          .update({
            payment_status: "paid",
            paid_at: nowIso,
            reference_number: midtransOrderId,
          })
          .eq("order_id", orderId);
      }

      // Auto-transition menunggu_validasi -> diproses so paid orders enter Kitchen PROSES tab immediately
      const currentStatus = String(orderRow?.status || "").trim().toLowerCase();
      if (
        currentStatus === "menunggu_validasi" ||
        currentStatus === "waiting_validation" ||
        currentStatus === "pending"
      ) {
        const { error: statusErr } = await supabase
          .from("orders")
          .update({ status: "diproses", updated_at: nowIso })
          .eq("id", orderId);
        if (statusErr) {
          await supabase
            .from("orders")
            .update({ status: "diproses" })
            .eq("id", orderId);
        }
      }

      // Auto-send HTML invoice email if not yet emailed
      let emailResult = { sent: false, message: "Skipped" };
      if (!paymentRow.invoice_emailed_at && orderRow) {
        let recipientEmail = String(orderRow.customer_email || "").trim();

        // Fallback 1: check profiles.email if customer_id is set
        if (!recipientEmail && orderRow.customer_id) {
          const { data: prof } = await supabase
            .from("profiles")
            .select("email")
            .eq("id", orderRow.customer_id)
            .maybeSingle();
          if (prof?.email) recipientEmail = String(prof.email).trim();
        }

        // Fallback 2: check Supabase Auth user email by customer_id
        if (!recipientEmail && orderRow.customer_id) {
          try {
            const { data: authUserRes } = await supabase.auth.admin.getUserById(
              String(orderRow.customer_id),
            );
            if (authUserRes?.user?.email) {
              recipientEmail = String(authUserRes.user.email).trim();
            }
          } catch (_) {}
        }

        if (
          recipientEmail &&
          recipientEmail.includes("@") &&
          !recipientEmail.toLowerCase().endsWith("@coffi.com")
        ) {
          const [{ data: rawItems }, { data: products }, { data: storeRow }] =
            await Promise.all([
              supabase.from("order_items").select("*").eq("order_id", orderId),
              supabase.from("products").select("id, name"),
              supabase.from("store_settings").select("*").limit(1).maybeSingle(),
            ]);

          const productNameById = new Map<string, string>();
          for (const p of (products || []) as Array<{ id: string; name: string }>) {
            productNameById.set(p.id, p.name);
          }

          const items: InvoiceItemPayload[] = (
            (rawItems || []) as Array<Record<string, unknown>>
          ).map((it) => {
            const pid = it.product_id ? String(it.product_id) : "";
            const qty = Number(it.quantity) || 1;
            const unitPrice = Number(it.unit_price) || 0;
            const subtotal = Number(it.subtotal) || qty * unitPrice;
            const name =
              (it.product_name && String(it.product_name).trim()) ||
              productNameById.get(pid) ||
              "Menu COFFI";
            return {
              product_name: name,
              quantity: qty,
              unit_price: unitPrice,
              subtotal,
              notes: it.notes ? String(it.notes) : null,
            };
          });

          const invoiceNumber = String(
            orderRow.invoice_number || orderRow.order_number || midtransOrderId,
          );
          const subtotalAmount = Number(
            orderRow.subtotal_amount ?? orderRow.subtotal ?? 0,
          );
          const taxAmount = Number(orderRow.tax_amount ?? orderRow.tax ?? 0);
          const totalAmount = Number(
            orderRow.total_amount ?? subtotalAmount + taxAmount,
          );

          // Atomically claim invoice_emailed_at before dispatching SMTP to prevent duplicate emails
          const { data: claimedRows } =
            totalAmount > 0
              ? await supabase
                  .from("payments")
                  .update({ invoice_emailed_at: nowIso })
                  .eq("order_id", orderId)
                  .is("invoice_emailed_at", null)
                  .select("id")
              : { data: [] };

          if (claimedRows && claimedRows.length > 0) {
            const outletName = String(storeRow?.outlet_name || "COFFI Bekasi");
            const taxLabel = String(
              orderRow.tax_label ||
                (storeRow?.tax_label
                  ? `${storeRow.tax_label} (${storeRow.tax_rate ?? 11}%)`
                  : "Pajak"),
            );

            const emailTask = (async () => {
              try {
                const res = await dispatchInvoiceEmailViaResend({
                  toEmail: recipientEmail,
                  outletName,
                  invoiceNumber,
                  queueNumber: makeQueueNumber(
                    invoiceNumber,
                    orderRow.queue_number,
                  ),
                  customerName: String(orderRow.customer_name || "Pelanggan"),
                  orderType: String(orderRow.order_type || "dine_in"),
                  paymentMethod: String(paymentRow.payment_method || "qris"),
                  paymentStatus: "paid",
                  createdAtIso: String(orderRow.created_at || nowIso),
                  subtotalAmount,
                  taxLabel,
                  taxAmount,
                  totalAmount,
                  orderNotes: orderRow.notes ? String(orderRow.notes) : null,
                  items,
                });
                if (!res.sent) {
                  await supabase
                    .from("payments")
                    .update({ invoice_emailed_at: null })
                    .eq("order_id", orderId);
                }
                return res;
              } catch (bgErr) {
                console.error("Webhook background email error:", bgErr);
                await supabase
                  .from("payments")
                  .update({ invoice_emailed_at: null })
                  .eq("order_id", orderId);
                return { sent: false, message: String(bgErr) };
              }
            })();

            if (
              typeof EdgeRuntime !== "undefined" &&
              typeof EdgeRuntime.waitUntil === "function"
            ) {
              EdgeRuntime.waitUntil(emailTask);
              emailResult = {
                sent: true,
                message: `Receipt sedang dikirim ke ${recipientEmail}`,
              };
            } else {
              emailResult = await emailTask;
            }
          } else {
            emailResult = { sent: true, message: "Already emailed" };
          }
        }
      }

      return new Response(
        JSON.stringify({
          ok: true,
          status: "paid",
          order_id: orderId,
          email_sent: emailResult.sent,
          email_message: emailResult.message,
        }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    if (isRefunded) {
      await supabase
        .from("payments")
        .update({ payment_status: "refunded" })
        .eq("order_id", orderId);
    }

    if (isFailed) {
      await supabase
        .from("payments")
        .update({ payment_status: "failed" })
        .eq("order_id", orderId);
      const { error: failErr } = await supabase
        .from("orders")
        .update({ status: "dibatalkan", updated_at: nowIso })
        .eq("id", orderId);
      if (failErr) {
        await supabase
          .from("orders")
          .update({ status: "dibatalkan" })
          .eq("id", orderId);
      }
    }

    return new Response(
      JSON.stringify({ ok: true, transaction_status: txStatus, order_id: orderId }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    console.error("midtrans-webhook error:", err);
    return new Response(
      JSON.stringify({ error: err instanceof Error ? err.message : String(err) }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
