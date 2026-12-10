// @ts-nocheck -- Runs on Supabase Edge Functions (Deno runtime)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  corsHeaders,
  dispatchInvoiceEmailViaResend,
  InvoiceItemPayload,
} from "../_shared/invoice_email.ts";

interface ChargeItemInput {
  id?: string;
  product_id?: string | null;
  product_name: string;
  quantity: number;
  unit_price: number;
  subtotal?: number;
  notes?: string | null;
}

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function extractValidProductIds(
  items: Array<Record<string, unknown>>,
): string[] {
  return Array.from(
    new Set(
      items
        .map((it) => String(it?.product_id || "").trim())
        .filter((id) => UUID_RE.test(id)),
    ),
  );
}

function getMidtransBaseUrl(): string {
  const isProd =
    (Deno.env.get("MIDTRANS_IS_PRODUCTION") || "false").toLowerCase() === "true";
  return isProd
    ? "https://api.midtrans.com/v2"
    : "https://api.sandbox.midtrans.com/v2";
}

function makeQueueNumber(invoiceNumber: string): string {
  const match = /(\d+)$/.exec((invoiceNumber || "").trim());
  if (match) {
    const num = parseInt(match[1], 10);
    if (!Number.isNaN(num) && num > 0) {
      return `#${String(num).padStart(2, "0")}`;
    }
  }
  return "#01";
}

function sanitizeMidtransOrderId(invoiceNumber: string, orderId: string): string {
  const cleanInv = (invoiceNumber || "COFFI")
    .replace(/[^A-Za-z0-9_-]/g, "-")
    .replace(/-+/g, "-")
    .slice(0, 28);
  const shortUuid = (orderId || crypto.randomUUID())
    .replace(/[^A-Za-z0-9]/g, "")
    .slice(0, 8);
  const nonce = crypto.randomUUID().replace(/-/g, "").slice(0, 4);
  return `${cleanInv}-${shortUuid}-${nonce}`.slice(0, 50);
}

async function computeSandboxScanSig(
  orderId: string,
  serverKey: string,
): Promise<string> {
  const bytes = new TextEncoder().encode(`coffi-scan:${orderId}:${serverKey}`);
  const hashBuf = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(hashBuf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("")
    .slice(0, 12);
}

const DEFAULT_SANDBOX_PAY_PAGE_URL =
  "https://wvionn.github.io/COFFI/pay.html";

function getSandboxPayPageBaseUrl(): string {
  const custom = (Deno.env.get("SANDBOX_PAY_PAGE_URL") || "").trim();
  return custom || DEFAULT_SANDBOX_PAY_PAGE_URL;
}

async function buildSandboxScanUrl(
  _supabaseUrl: string,
  orderId: string,
  serverKey: string,
): Promise<string> {
  const sig = await computeSandboxScanSig(orderId, serverKey);
  const payBase = getSandboxPayPageBaseUrl().replace(/\?+$/, "");
  const sep = payBase.includes("?") ? "&" : "?";
  return `${payBase}${sep}p=${encodeURIComponent(orderId)}&s=${sig}`;
}

async function loadScanOrderSummary(
  supabase: ReturnType<typeof createClient>,
  orderId: string,
) {
  const [{ data: orderRow }, { data: payRows }, { data: rawItems }, { data: products }, { data: storeRow }] =
    await Promise.all([
      supabase.from("orders").select("*").eq("id", orderId).maybeSingle(),
      supabase.from("payments").select("*").eq("order_id", orderId).limit(1),
      supabase.from("order_items").select("*").eq("order_id", orderId),
      supabase.from("products").select("id, name"),
      supabase.from("store_settings").select("*").limit(1).maybeSingle(),
    ]);

  if (!orderRow) return null;
  const payRow = payRows?.[0] ?? null;

  const productNameById = new Map<string, string>();
  for (const p of (products || []) as Array<{ id: string; name: string }>) {
    productNameById.set(p.id, p.name);
  }

  const items: InvoiceItemPayload[] = ((rawItems || []) as Array<Record<string, unknown>>).map(
    (it) => {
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
    },
  );

  const invoiceNumber = String(
    orderRow.invoice_number ||
      orderRow.order_number ||
      payRow?.midtrans_order_id ||
      `COFFI-${orderId.slice(0, 8).toUpperCase()}`,
  );
  const subtotalAmount = Number(
    orderRow.subtotal_amount ?? orderRow.subtotal ?? 0,
  );
  const taxAmount = Number(orderRow.tax_amount ?? orderRow.tax ?? 0);
  const totalAmount = Number(
    orderRow.total_amount ?? payRow?.amount_paid ?? subtotalAmount + taxAmount,
  );
  const outletName = String(storeRow?.outlet_name || "COFFI Bekasi");
  const taxLabel = String(
    orderRow.tax_label ||
      (storeRow?.tax_label
        ? `${storeRow.tax_label} (${storeRow.tax_rate ?? 11}%)`
        : "PPN (11%)"),
  );
  const payStatus = String(payRow?.payment_status || "").toLowerCase();
  const orderStatus = String(orderRow.status || "").toLowerCase();
  const isCancelled = orderStatus === "dibatalkan" || orderStatus === "cancelled";
  const isValidated =
    !isCancelled &&
    orderStatus !== "menunggu_validasi" &&
    orderStatus !== "waiting_validation";
  const isPaid = payStatus === "paid" || isValidated;

  return {
    order_id: orderId,
    outlet_name: outletName,
    invoice_number: invoiceNumber,
    queue_number: makeQueueNumber(invoiceNumber),
    customer_name: String(orderRow.customer_name || "Pelanggan"),
    customer_email: String(orderRow.customer_email || "").trim(),
    order_type: String(orderRow.order_type || "dine_in"),
    order_status: orderStatus || "menunggu_validasi",
    payment_method: String(payRow?.payment_method || "qris"),
    payment_status: payStatus || "pending",
    midtrans_order_id:
      payRow?.midtrans_order_id ||
      payRow?.reference_number ||
      `SANDBOX-${orderId.slice(0, 8).toUpperCase()}`,
    subtotal_amount: subtotalAmount,
    tax_label: taxLabel,
    tax_amount: taxAmount,
    total_amount: totalAmount,
    is_paid: isPaid,
    is_validated: isValidated,
    is_cancelled: isCancelled,
    invoice_emailed: Boolean(payRow?.invoice_emailed_at),
    created_at: String(orderRow.created_at || new Date().toISOString()),
    paid_at: payRow?.paid_at ? String(payRow.paid_at) : null,
    items,
  };
}

function formatRupiahText(amount: number): string {
  const rounded = Math.round(Number(amount) || 0);
  return `Rp ${rounded.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ".")}`;
}

async function updateOrderStatusSafe(
  supabase: ReturnType<typeof createClient>,
  orderId: string,
  newStatus: string,
  nowIso: string,
) {
  const { error } = await supabase
    .from("orders")
    .update({ status: newStatus, updated_at: nowIso })
    .eq("id", orderId);
  if (error) {
    console.warn(
      `orders update with updated_at failed (${orderId}), retrying status-only:`,
      error.message,
    );
    const { error: fallbackErr } = await supabase
      .from("orders")
      .update({ status: newStatus })
      .eq("id", orderId);
    if (fallbackErr) {
      console.error(
        `orders status-only update failed (${orderId}):`,
        fallbackErr.message,
      );
    }
  }
}

async function markPaidAndEmail(
  supabase: ReturnType<typeof createClient>,
  orderId: string,
  midtransOrderId: string,
  midtransTxId: string | null,
  fallbackEmail?: string,
) {
  const nowIso = new Date().toISOString();

  // Check if payment already marked paid & emailed (safe against duplicate rows)
  const { data: existingPayList } = await supabase
    .from("payments")
    .select("*")
    .eq("order_id", orderId)
    .limit(1);
  const existingPay = existingPayList?.[0] ?? null;

  const wasAlreadyPaid =
    String(existingPay?.payment_status || "").toLowerCase() === "paid";
  const resolvedPaidAt =
    wasAlreadyPaid && existingPay?.paid_at
      ? String(existingPay.paid_at)
      : nowIso;

  // Update payment status to paid
  const payUpdate: Record<string, unknown> = {
    payment_status: "paid",
    paid_at: resolvedPaidAt,
    reference_number: midtransOrderId,
  };
  if (midtransTxId) payUpdate.midtrans_transaction_id = midtransTxId;

  const { error: payErr } = await supabase
    .from("payments")
    .update(payUpdate)
    .eq("order_id", orderId);
  if (payErr) {
    await supabase
      .from("payments")
      .update({
        payment_status: "paid",
        paid_at: resolvedPaidAt,
        reference_number: midtransOrderId,
      })
      .eq("order_id", orderId);
  }

  // Move settled digital order directly into Kitchen KDS (`pending`)
  // while never regressing orders already in progress, completed, or cancelled.
  const { data: orderRow } = await supabase
    .from("orders")
    .select("*")
    .eq("id", orderId)
    .maybeSingle();

  const currentOrderStatus = String(orderRow?.status || "")
    .trim()
    .toLowerCase();
  if (
    orderRow &&
    (currentOrderStatus === "menunggu_validasi" ||
      currentOrderStatus === "waiting_validation" ||
      currentOrderStatus === "")
  ) {
    await updateOrderStatusSafe(supabase, orderId, "pending", nowIso);
  }

  // Send invoice email (LUNAS) once if not already sent
  if (existingPay?.invoice_emailed_at) {
    return { emailSent: true, emailMessage: "Invoice sudah terkirim sebelumnya." };
  }

  const rawOrderEmail = (orderRow?.customer_email || "").toString().trim();
  const rawFallbackEmail = (fallbackEmail || "").toString().trim();
  const isDummyDemoEmail = (e: string) =>
    e.toLowerCase().endsWith("@coffi.com");

  let targetEmail =
    rawFallbackEmail.includes("@") && !isDummyDemoEmail(rawFallbackEmail)
      ? rawFallbackEmail
      : rawOrderEmail.includes("@") && !isDummyDemoEmail(rawOrderEmail)
        ? rawOrderEmail
        : "";

  if (!targetEmail && orderRow?.customer_id) {
    const { data: prof } = await supabase
      .from("profiles")
      .select("email")
      .eq("id", orderRow.customer_id)
      .maybeSingle();
    const profEmail = prof?.email ? String(prof.email).trim() : "";
    if (profEmail.includes("@") && !isDummyDemoEmail(profEmail)) {
      targetEmail = profEmail;
    }
  }

  if (!targetEmail) {
    return {
      emailSent: false,
      emailMessage:
        "Email penerima belum diisi dengan email aktif (bukan akun demo @coffi.com).",
    };
  }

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

  const items: InvoiceItemPayload[] = ((rawItems || []) as Array<Record<string, unknown>>).map(
    (it) => {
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
    },
  );

  const invoiceNumber = String(
    orderRow?.invoice_number || orderRow?.order_number || midtransOrderId,
  );
  const subtotalAmount = Number(orderRow?.subtotal_amount ?? orderRow?.subtotal ?? 0);
  const taxAmount = Number(orderRow?.tax_amount ?? orderRow?.tax ?? 0);
  const totalAmount = Number(orderRow?.total_amount ?? subtotalAmount + taxAmount);
  const outletName = String(storeRow?.outlet_name || "COFFI Bekasi");
  const taxLabel = String(
    orderRow?.tax_label ||
      (storeRow?.tax_label
        ? `${storeRow.tax_label} (${storeRow.tax_rate ?? 11}%)`
        : "Pajak"),
  );

  const emailRes = await dispatchInvoiceEmailViaResend({
    toEmail: targetEmail,
    outletName,
    invoiceNumber,
    queueNumber: makeQueueNumber(invoiceNumber),
    customerName: String(orderRow?.customer_name || "Pelanggan"),
    orderType: String(orderRow?.order_type || "dine_in"),
    paymentMethod: String(existingPay?.payment_method || "qris"),
    paymentStatus: "paid",
    createdAtIso: String(orderRow?.created_at || nowIso),
    subtotalAmount,
    taxLabel,
    taxAmount,
    totalAmount,
    orderNotes: orderRow?.notes ? String(orderRow.notes) : null,
    items,
  });

  if (emailRes.sent) {
    await supabase
      .from("payments")
      .update({ invoice_emailed_at: new Date().toISOString() })
      .eq("order_id", orderId);
  }

  return { emailSent: emailRes.sent, emailMessage: emailRes.message };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const serverKey = (Deno.env.get("MIDTRANS_SERVER_KEY") || "").trim();
    if (!serverKey) {
      return new Response(
        JSON.stringify({
          error:
            "MIDTRANS_SERVER_KEY belum diatur di Supabase Edge Function Secrets.",
        }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    const supabase = createClient(supabaseUrl, serviceRoleKey);
    const authHeader = `Basic ${btoa(`${serverKey}:`)}`;
    const midtransBase = getMidtransBaseUrl();
    const isSandbox = midtransBase.includes("sandbox");

    // ------------------------------------------------------------------
    // GET: REAL PHONE CAMERA SCAN-TO-PAY (STRICTLY SANDBOX-ONLY!)
    // Scanning the QRIS on screen with any phone camera opens this link,
    // settles the payment, fires Supabase Realtime to the app, and emails invoice.
    // ------------------------------------------------------------------
    if (req.method === "HEAD") {
      return new Response(null, { status: 200, headers: corsHeaders });
    }

    if (req.method === "GET") {
      if (!isSandbox) {
        return new Response(
          "Simulasi scan kamera hanya aktif di mode Midtrans Sandbox.",
          {
            status: 403,
            headers: { "Content-Type": "text/plain; charset=utf-8" },
          },
        );
      }

      const url = new URL(req.url);
      const orderId = (url.searchParams.get("p") || "").trim();
      const sig = (url.searchParams.get("s") || "").trim();

      if (!orderId || !sig) {
        return new Response("QRIS COFFI tidak valid atau tidak lengkap.", {
          status: 400,
          headers: { "Content-Type": "text/plain; charset=utf-8" },
        });
      }

      const expectedSig = await computeSandboxScanSig(orderId, serverKey);
      if (sig !== expectedSig) {
        return new Response("Tanda tangan QRIS tidak valid.", {
          status: 403,
          headers: { "Content-Type": "text/plain; charset=utf-8" },
        });
      }

      const [{ data: orderRow }, { data: payRows }, { data: storeRow }] =
        await Promise.all([
          supabase.from("orders").select("*").eq("id", orderId).maybeSingle(),
          supabase
            .from("payments")
            .select("*")
            .eq("order_id", orderId)
            .limit(1),
          supabase.from("store_settings").select("outlet_name").limit(1).maybeSingle(),
        ]);
      const payRow = payRows?.[0] ?? null;

      if (!orderRow) {
        return new Response("Pesanan tidak ditemukan.", {
          status: 404,
          headers: { "Content-Type": "text/plain; charset=utf-8" },
        });
      }

      const resolvedRef = String(
        payRow?.midtrans_order_id ||
          payRow?.reference_number ||
          `SANDBOX-${orderId.slice(0, 8).toUpperCase()}`,
      );
      const camTxId = `sandbox-cam-${crypto.randomUUID().slice(0, 12)}`;

      await markPaidAndEmail(
        supabase,
        orderId,
        resolvedRef,
        camTxId,
        orderRow?.customer_email ? String(orderRow.customer_email) : "",
      );

      const redirectUrl = await buildSandboxScanUrl(supabaseUrl, orderId, serverKey);
      return Response.redirect(redirectUrl, 302);
    }

    const body = await req.json();
    const action = String(body?.action || "charge");

    // ------------------------------------------------------------------
    // ACTION 0A: GET ORDER DETAILS FOR MOBILE QRIS PAYMENT UI (SANDBOX-ONLY)
    // ------------------------------------------------------------------
    if (action === "get_scan_order") {
      if (!isSandbox) {
        return new Response(
          JSON.stringify({
            error: "Halaman pembayaran Sandbox hanya aktif di mode Sandbox.",
          }),
          { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const orderId = String(body?.order_id || "").trim();
      const sig = String(body?.sig || "").trim();
      if (!orderId || !sig) {
        return new Response(
          JSON.stringify({ error: "Parameter QRIS tidak lengkap." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const expectedSig = await computeSandboxScanSig(orderId, serverKey);
      if (sig !== expectedSig) {
        return new Response(
          JSON.stringify({ error: "Tanda tangan QRIS tidak valid." }),
          { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const summary = await loadScanOrderSummary(supabase, orderId);
      if (!summary) {
        return new Response(
          JSON.stringify({ error: "Pesanan tidak ditemukan." }),
          { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      return new Response(JSON.stringify(summary), {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    // ------------------------------------------------------------------
    // ACTION 0B: CONFIRM PAYMENT FROM MOBILE QRIS UI (SANDBOX-ONLY)
    // ------------------------------------------------------------------
    if (action === "confirm_sandbox_scan") {
      if (!isSandbox) {
        return new Response(
          JSON.stringify({
            error: "Konfirmasi pembayaran Sandbox hanya aktif di mode Sandbox.",
          }),
          { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const orderId = String(body?.order_id || "").trim();
      const sig = String(body?.sig || "").trim();
      const walletName = String(body?.wallet_name || "GoPay").trim().slice(0, 32);

      if (!orderId || !sig) {
        return new Response(
          JSON.stringify({ error: "Parameter QRIS tidak lengkap." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const expectedSig = await computeSandboxScanSig(orderId, serverKey);
      if (sig !== expectedSig) {
        return new Response(
          JSON.stringify({ error: "Tanda tangan QRIS tidak valid." }),
          { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const existingSummary = await loadScanOrderSummary(supabase, orderId);
      if (!existingSummary) {
        return new Response(
          JSON.stringify({ error: "Pesanan tidak ditemukan." }),
          { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const camTxId = `sandbox-qris-${crypto.randomUUID().slice(0, 12)}`;
      const emailRes = await markPaidAndEmail(
        supabase,
        orderId,
        String(existingSummary.midtrans_order_id),
        camTxId,
        existingSummary.customer_email,
      );
      const updatedSummary = await loadScanOrderSummary(supabase, orderId);
      const responseSummary = updatedSummary ?? existingSummary;

      return new Response(
        JSON.stringify({
          ...responseSummary,
          is_paid: true,
          payment_status: "paid",
          is_validated: !responseSummary.is_cancelled,
          is_cancelled: responseSummary.is_cancelled,
          wallet_name: walletName,
          paid_at: responseSummary.paid_at || new Date().toISOString(),
          email_sent: emailRes.emailSent,
          email_message: emailRes.emailMessage,
        }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // ------------------------------------------------------------------
    // ACTION 0C: GET SANDBOX CAMERA SCAN URL FOR EXISTING PENDING ORDER
    // ------------------------------------------------------------------
    if (action === "sandbox_scan_url") {
      if (!isSandbox) {
        return new Response(
          JSON.stringify({ is_sandbox: false, sandbox_scan_url: null }),
          { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }
      const orderId = String(body?.order_id || "").trim();
      if (!orderId) {
        return new Response(
          JSON.stringify({ error: "order_id wajib diisi." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }
      const scanUrl = await buildSandboxScanUrl(supabaseUrl, orderId, serverKey);
      return new Response(
        JSON.stringify({ is_sandbox: true, sandbox_scan_url: scanUrl }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // ------------------------------------------------------------------
    // ACTION 1: CHECK STATUS DIRECTLY FROM MIDTRANS CORE API
    // ------------------------------------------------------------------
    if (action === "check_status") {
      const orderId = String(body?.order_id || "").trim();
      const midtransOrderId = String(body?.midtrans_order_id || "").trim();
      const customerEmail = String(body?.customer_email || "").trim();

      if (!midtransOrderId || !orderId) {
        return new Response(
          JSON.stringify({ error: "order_id dan midtrans_order_id wajib diisi." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const statusRes = await fetch(
        `${midtransBase}/${encodeURIComponent(midtransOrderId)}/status`,
        {
          method: "GET",
          headers: {
            Accept: "application/json",
            Authorization: authHeader,
          },
        },
      );
      const statusJson = await statusRes.json();
      const txStatus = String(statusJson?.transaction_status || "pending").toLowerCase();
      const fraudStatus = String(statusJson?.fraud_status || "accept").toLowerCase();

      const isPaid =
        txStatus === "settlement" ||
        (txStatus === "capture" && fraudStatus === "accept");
      const isFailed =
        txStatus === "expire" || txStatus === "cancel" || txStatus === "deny";

      let emailSent = false;
      let emailMessage = "";

      if (isPaid) {
        const res = await markPaidAndEmail(
          supabase,
          orderId,
          midtransOrderId,
          statusJson?.transaction_id ? String(statusJson.transaction_id) : null,
          customerEmail,
        );
        emailSent = res.emailSent;
        emailMessage = res.emailMessage;
      } else if (isFailed) {
        await supabase
          .from("payments")
          .update({ payment_status: "failed" })
          .eq("order_id", orderId);
        await updateOrderStatusSafe(
          supabase,
          orderId,
          "dibatalkan",
          new Date().toISOString(),
        );
      }

      return new Response(
        JSON.stringify({
          transaction_status: txStatus,
          is_paid: isPaid,
          is_failed: isFailed,
          email_sent: emailSent,
          email_message: emailMessage,
          raw_status_message: statusJson?.status_message || null,
        }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // ------------------------------------------------------------------
    // ACTION 1B: 1-CLICK SANDBOX SETTLEMENT (STRICTLY SANDBOX-ONLY!)
    // ------------------------------------------------------------------
    if (action === "simulate_sandbox_pay") {
      if (!midtransBase.includes("sandbox")) {
        return new Response(
          JSON.stringify({
            error:
              "Simulasi pembayaran 1-klik hanya diperbolehkan di mode Midtrans Sandbox.",
          }),
          { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      const orderId = String(body?.order_id || "").trim();
      const midtransOrderId = String(body?.midtrans_order_id || "").trim();
      const customerEmail = String(body?.customer_email || "").trim();

      if (!orderId) {
        return new Response(
          JSON.stringify({ error: "order_id wajib diisi." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }

      if (
        customerEmail.includes("@") &&
        !customerEmail.toLowerCase().endsWith("@coffi.com")
      ) {
        await supabase
          .from("orders")
          .update({ customer_email: customerEmail })
          .eq("id", orderId);
      }

      const resolvedRef =
        midtransOrderId || `SANDBOX-${orderId.slice(0, 8).toUpperCase()}`;
      const simTxId = `sandbox-sim-${crypto.randomUUID().slice(0, 12)}`;

      const res = await markPaidAndEmail(
        supabase,
        orderId,
        resolvedRef,
        simTxId,
        customerEmail,
      );

      return new Response(
        JSON.stringify({
          transaction_status: "settlement",
          is_paid: true,
          is_failed: false,
          simulated: true,
          email_sent: res.emailSent,
          email_message: res.emailMessage,
        }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // ------------------------------------------------------------------
    // ACTION 2: CREATE MIDTRANS CORE API CHARGE (QRIS OR BANK TRANSFER VA)
    // Server-side price recalculation from DB products & store_settings!
    // ------------------------------------------------------------------
    const orderId = String(body?.order_id || "").trim();
    const invoiceNumber = String(body?.invoice_number || "").trim();
    const clientGrossAmount = Math.round(Number(body?.gross_amount || 0));
    const paymentType = String(body?.payment_type || "qris").toLowerCase();
    const bank = String(body?.bank || "bca").toLowerCase();
    const customerName = String(body?.customer_name || "Pelanggan").trim();
    const customerEmail = String(body?.customer_email || "").trim();
    const rawItems = Array.isArray(body?.items)
      ? (body.items as ChargeItemInput[])
      : [];
    const clientTaxAmount = Math.round(Number(body?.tax_amount || 0));

    if (!orderId) {
      return new Response(
        JSON.stringify({ error: "order_id wajib diisi." }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const rawProductIds = extractValidProductIds(
      rawItems as unknown as Array<Record<string, unknown>>,
    );

    // Fetch order, items, filtered products, store_settings & existing payment in 1 parallel round-trip
    const [
      { data: dbOrderRow },
      { data: dbOrderItems },
      { data: dbProductsInitial },
      { data: dbStoreRow },
      { data: existingChargeRows },
    ] = await Promise.all([
      supabase.from("orders").select("*").eq("id", orderId).maybeSingle(),
      supabase.from("order_items").select("*").eq("order_id", orderId),
      rawProductIds.length > 0
        ? supabase
            .from("products")
            .select("id, name, price")
            .in("id", rawProductIds)
        : Promise.resolve({ data: [] as Array<Record<string, unknown>> }),
      supabase.from("store_settings").select("*").limit(1).maybeSingle(),
      supabase.from("payments").select("*").eq("order_id", orderId).limit(1),
    ]);

    const rawIdSet = new Set(rawProductIds);
    const missingDbProductIds = extractValidProductIds(
      (dbOrderItems || []) as Array<Record<string, unknown>>,
    ).filter((id) => !rawIdSet.has(id));
    const dbProductsExtra =
      missingDbProductIds.length > 0
        ? (
            await supabase
              .from("products")
              .select("id, name, price")
              .in("id", missingDbProductIds)
          ).data || []
        : [];
    const dbProducts = [...(dbProductsInitial || []), ...dbProductsExtra];

    const productCatalog = new Map<string, { name: string; price: number }>();
    for (const p of dbProducts as Array<Record<string, unknown>>) {
      const pid = String(p.id || "");
      if (pid) {
        productCatalog.set(pid, {
          name: String(p.name || "Menu COFFI"),
          price: Math.max(0, Math.round(Number(p.price) || 0)),
        });
      }
    }

    const sourceItems: Array<Record<string, unknown>> =
      Array.isArray(dbOrderItems) && dbOrderItems.length > 0
        ? (dbOrderItems as Array<Record<string, unknown>>)
        : (rawItems as unknown as Array<Record<string, unknown>>);

    const itemDetails: Array<{
      id: string;
      price: number;
      quantity: number;
      name: string;
    }> = [];
    let verifiedSubtotal = 0;

    sourceItems.forEach((item, idx) => {
      const pid = item.product_id ? String(item.product_id) : "";
      const catalogEntry = pid ? productCatalog.get(pid) : undefined;
      const qty = Math.max(1, Math.round(Number(item.quantity) || 1));
      const reportedUnit = Math.max(0, Math.round(Number(item.unit_price) || 0));
      // Never allow client price below authoritative DB product price
      const verifiedUnitPrice = catalogEntry
        ? Math.max(catalogEntry.price, reportedUnit)
        : reportedUnit;
      const resolvedName = String(
        (item.product_name && String(item.product_name).trim()) ||
          catalogEntry?.name ||
          "Menu COFFI",
      ).slice(0, 50);

      verifiedSubtotal += verifiedUnitPrice * qty;
      itemDetails.push({
        id: String(pid || item.id || `item-${idx + 1}`).slice(0, 50),
        price: verifiedUnitPrice,
        quantity: qty,
        name: resolvedName,
      });
    });

    let taxAmount = 0;
    if (verifiedSubtotal > 0) {
      if (dbStoreRow) {
        const taxEnabled = dbStoreRow.is_tax_enabled !== false;
        const taxRate = Number(dbStoreRow.tax_rate ?? 0);
        taxAmount =
          taxEnabled && taxRate > 0
            ? Math.round(verifiedSubtotal * (taxRate / 100))
            : 0;
      } else if (dbOrderRow) {
        taxAmount = Math.max(
          0,
          Math.round(Number(dbOrderRow.tax_amount ?? dbOrderRow.tax ?? clientTaxAmount)),
        );
      } else {
        taxAmount = Math.max(0, clientTaxAmount);
      }
    }

    const grossAmount =
      verifiedSubtotal > 0
        ? verifiedSubtotal + taxAmount
        : Math.max(
            0,
            Math.round(Number(dbOrderRow?.total_amount ?? clientGrossAmount)),
          );

    if (grossAmount <= 0) {
      return new Response(
        JSON.stringify({
          error: "Total tagihan pesanan tidak valid (<= 0).",
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // Reuse existing payment row fetched in the initial Promise.all
    const existingChargeRow = existingChargeRows?.[0] ?? null;

    if (
      existingChargeRow &&
      String(existingChargeRow.payment_status || "").toLowerCase() === "paid"
    ) {
      // Self-heal any previously paid order whose status got stuck on menunggu_validasi
      const currentStatus = String(dbOrderRow?.status || "").trim().toLowerCase();
      if (
        currentStatus === "menunggu_validasi" ||
        currentStatus === "waiting_validation"
      ) {
        await updateOrderStatusSafe(
          supabase,
          orderId,
          "pending",
          new Date().toISOString(),
        );
      }
      return new Response(
        JSON.stringify({
          order_id: orderId,
          midtrans_order_id:
            existingChargeRow.midtrans_order_id ||
            existingChargeRow.reference_number ||
            null,
          transaction_id: existingChargeRow.midtrans_transaction_id || null,
          transaction_status: "settlement",
          already_paid: true,
          payment_type: existingChargeRow.payment_method || paymentType,
          gross_amount: grossAmount,
          qr_string: existingChargeRow.qr_string || null,
          qr_url: existingChargeRow.qr_url || null,
          va_number: existingChargeRow.va_number || null,
          bank_name: existingChargeRow.bank_name || null,
          expires_at: existingChargeRow.expires_at || null,
          is_sandbox: isSandbox,
          sandbox_scan_url: null,
        }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const wantsTransfer =
      paymentType === "transfer" || paymentType === "bank_transfer";
    const existingQrString = String(existingChargeRow?.qr_string || "").trim();
    const existingQrUrl = String(existingChargeRow?.qr_url || "").trim();
    const existingVaNumber = String(existingChargeRow?.va_number || "").trim();
    const existingMethod = String(existingChargeRow?.payment_method || "")
      .trim()
      .toLowerCase();
    const samePaymentChannel = wantsTransfer
      ? existingMethod === "transfer" || existingMethod === "bank_transfer"
      : existingMethod === "qris" ||
        existingMethod === "cashless" ||
        existingMethod === "";
    const existingHasPayload = wantsTransfer
      ? existingVaNumber.length > 0
      : existingQrString.length > 0 || existingQrUrl.length > 0;
    const existingExpiryMs = existingChargeRow?.expires_at
      ? Date.parse(String(existingChargeRow.expires_at))
      : NaN;
    const existingStillValid =
      !Number.isNaN(existingExpiryMs) && existingExpiryMs > Date.now() + 60_000;

    if (
      existingChargeRow &&
      String(existingChargeRow.payment_status || "").toLowerCase() === "pending" &&
      samePaymentChannel &&
      existingHasPayload &&
      existingStillValid
    ) {
      const reusedScanUrl = isSandbox
        ? await buildSandboxScanUrl(supabaseUrl, orderId, serverKey)
        : null;
      return new Response(
        JSON.stringify({
          order_id: orderId,
          midtrans_order_id:
            existingChargeRow.midtrans_order_id ||
            existingChargeRow.reference_number ||
            null,
          transaction_id: existingChargeRow.midtrans_transaction_id || null,
          transaction_status: "pending",
          payment_type: existingChargeRow.payment_method || paymentType,
          gross_amount: grossAmount,
          qr_string: existingQrString || null,
          qr_url: existingQrUrl || null,
          va_number: existingVaNumber || null,
          bank_name: existingChargeRow.bank_name || null,
          expires_at: existingChargeRow.expires_at || null,
          is_sandbox: isSandbox,
          sandbox_scan_url: reusedScanUrl,
          simulator_url: isSandbox
            ? wantsTransfer
              ? "https://simulator.sandbox.midtrans.com/"
              : "https://simulator.sandbox.midtrans.com/v2/qris/index"
            : null,
        }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const midtransOrderId = sanitizeMidtransOrderId(invoiceNumber, orderId);

    if (taxAmount > 0 && itemDetails.length > 0) {
      itemDetails.push({
        id: "TAX",
        price: taxAmount,
        quantity: 1,
        name: "Pajak (PB1/PPN)",
      });
    }

    const runningSum = itemDetails.reduce(
      (acc, it) => acc + it.price * it.quantity,
      0,
    );
    const diff = grossAmount - runningSum;
    if (diff !== 0 && itemDetails.length > 0) {
      itemDetails.push({
        id: "ADJUSTMENT",
        price: diff,
        quantity: 1,
        name: "Pembulatan",
      });
    }

    const chargePayload: Record<string, unknown> = {
      transaction_details: {
        order_id: midtransOrderId,
        gross_amount: grossAmount,
      },
      custom_expiry: {
        expiry_duration: 15,
        unit: "minute",
      },
      customer_details: {
        first_name: customerName.slice(0, 50),
        ...(customerEmail.includes("@") ? { email: customerEmail } : {}),
      },
      ...(itemDetails.length > 0 ? { item_details: itemDetails } : {}),
    };

    if (paymentType === "transfer" || paymentType === "bank_transfer") {
      if (bank === "mandiri") {
        chargePayload.payment_type = "echannel";
        chargePayload.echannel = {
          bill_info1: "Pembayaran COFFI",
          bill_info2: invoiceNumber || midtransOrderId,
        };
      } else {
        const supportedBank = ["bca", "bni", "bri", "cimb"].includes(bank)
          ? bank
          : "bca";
        chargePayload.payment_type = "bank_transfer";
        chargePayload.bank_transfer = { bank: supportedBank };
      }
    } else {
      chargePayload.payment_type = "qris";
      chargePayload.qris = { acquirer: "gopay" };
    }

    const midtransRes = await fetch(`${midtransBase}/charge`, {
      method: "POST",
      headers: {
        Accept: "application/json",
        "Content-Type": "application/json",
        Authorization: authHeader,
      },
      body: JSON.stringify(chargePayload),
    });

    const chargeJson = await midtransRes.json();
    const statusCode = String(chargeJson?.status_code || "");

    if (!midtransRes.ok || (statusCode !== "201" && statusCode !== "200")) {
      console.error("Midtrans charge error:", chargeJson);
      return new Response(
        JSON.stringify({
          error:
            chargeJson?.status_message ||
            "Gagal membuat transaksi Midtrans Core API.",
          details: chargeJson,
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // Parse QRIS string/url or VA number from Midtrans Core API response
    const actions = Array.isArray(chargeJson?.actions)
      ? (chargeJson.actions as Array<{ name?: string; url?: string }>)
      : [];
    const qrAction = actions.find(
      (a) => a.name === "generate-qr-code-v2" || a.name === "generate-qr-code",
    );
    const qrUrl = qrAction?.url ? String(qrAction.url).trim() || null : null;
    const qrString = chargeJson?.qr_string
      ? String(chargeJson.qr_string).trim() || null
      : null;

    let vaNumber: string | null = null;
    let resolvedBank: string | null = null;
    if (Array.isArray(chargeJson?.va_numbers) && chargeJson.va_numbers.length > 0) {
      vaNumber = String(chargeJson.va_numbers[0].va_number || "").trim() || null;
      resolvedBank = String(chargeJson.va_numbers[0].bank || bank).toUpperCase();
    } else if (chargeJson?.bill_key) {
      vaNumber = `${chargeJson.biller_code || ""} ${chargeJson.bill_key}`.trim() || null;
      resolvedBank = "MANDIRI";
    } else if (chargeJson?.permata_va_number) {
      vaNumber = String(chargeJson.permata_va_number).trim() || null;
      resolvedBank = "PERMATA";
    }

    if (!wantsTransfer && !qrUrl && !qrString) {
      console.error("Midtrans QRIS charge missing qr_url and qr_string:", chargeJson);
      return new Response(
        JSON.stringify({
          error:
            "Midtrans tidak mengembalikan kode QRIS (qr_url / qr_string kosong). Silakan coba generate ulang.",
          details: chargeJson,
        }),
        { status: 502, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    if (wantsTransfer && !vaNumber) {
      console.error("Midtrans VA charge missing va_number:", chargeJson);
      return new Response(
        JSON.stringify({
          error:
            "Midtrans tidak mengembalikan nomor Virtual Account. Silakan coba generate ulang.",
          details: chargeJson,
        }),
        { status: 502, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const expiryTimeRaw = chargeJson?.expiry_time
      ? String(chargeJson.expiry_time)
      : null;
    // Midtrans returns "YYYY-MM-DD HH:mm:ss" in WIB (+07:00)
    const expiresAtIso = expiryTimeRaw
      ? expiryTimeRaw.includes("T")
        ? expiryTimeRaw
        : `${expiryTimeRaw.replace(" ", "T")}+07:00`
      : new Date(Date.now() + 15 * 60 * 1000).toISOString();

    const transactionId = chargeJson?.transaction_id
      ? String(chargeJson.transaction_id)
      : null;

    // Persist reconciled order metadata & Midtrans payment details in parallel
    const needsTotalSync =
      Boolean(dbOrderRow) &&
      Math.round(Number(dbOrderRow?.total_amount || 0)) !== grossAmount;
    const needsEmailSync =
      customerEmail.includes("@") &&
      String(dbOrderRow?.customer_email || "").trim().toLowerCase() !==
        customerEmail.toLowerCase();

    const syncOrderTask = async () => {
      if (!needsTotalSync && !needsEmailSync) return;
      const primaryOrderPatch: Record<string, unknown> = {
        ...(needsEmailSync ? { customer_email: customerEmail } : {}),
        ...(needsTotalSync
          ? {
              subtotal_amount: verifiedSubtotal,
              tax_amount: taxAmount,
              total_amount: grossAmount,
            }
          : {}),
      };
      const { error: orderUpdateErr } = await supabase
        .from("orders")
        .update(primaryOrderPatch)
        .eq("id", orderId);
      if (orderUpdateErr && needsTotalSync) {
        await supabase
          .from("orders")
          .update({
            ...(needsEmailSync ? { customer_email: customerEmail } : {}),
            subtotal: verifiedSubtotal,
            tax: taxAmount,
            total_amount: grossAmount,
          })
          .eq("id", orderId);
      }
    };

    const normalizedMethod = wantsTransfer ? "transfer" : "qris";
    const paymentMetaUpdate: Record<string, unknown> = {
      payment_method: normalizedMethod,
      payment_status: "pending",
      reference_number: midtransOrderId,
      midtrans_order_id: midtransOrderId,
      midtrans_transaction_id: transactionId,
      qr_string: qrString,
      qr_url: qrUrl,
      va_number: vaNumber,
      bank_name: resolvedBank,
      expires_at: expiresAtIso,
    };

    const syncPaymentTask = async () => {
      if (existingChargeRow?.id) {
        const { error: updatePayErr } = await supabase
          .from("payments")
          .update(paymentMetaUpdate)
          .eq("order_id", orderId);
        if (updatePayErr) {
          await supabase
            .from("payments")
            .update({
              payment_status: "pending",
              reference_number: midtransOrderId,
            })
            .eq("order_id", orderId);
        }
      } else {
        const { error: insertPayErr } = await supabase.from("payments").insert({
          order_id: orderId,
          payment_method: normalizedMethod,
          amount_paid: grossAmount,
          change_amount: 0,
          ...paymentMetaUpdate,
        });
        if (insertPayErr) {
          await supabase.from("payments").insert({
            order_id: orderId,
            payment_method: normalizedMethod,
            amount_paid: grossAmount,
            change_amount: 0,
            payment_status: "pending",
            reference_number: midtransOrderId,
          });
        }
      }
    };

    const [sandboxScanUrl] = await Promise.all([
      isSandbox
        ? buildSandboxScanUrl(supabaseUrl, orderId, serverKey)
        : Promise.resolve(null),
      syncOrderTask(),
      syncPaymentTask(),
    ]);

    return new Response(
      JSON.stringify({
        order_id: orderId,
        midtrans_order_id: midtransOrderId,
        transaction_id: transactionId,
        transaction_status: chargeJson?.transaction_status || "pending",
        payment_type: chargeJson?.payment_type || paymentType,
        gross_amount: grossAmount,
        qr_string: qrString,
        qr_url: qrUrl,
        va_number: vaNumber,
        bank_name: resolvedBank,
        expires_at: expiresAtIso,
        is_sandbox: isSandbox,
        sandbox_scan_url: sandboxScanUrl,
        simulator_url: isSandbox
          ? paymentType === "transfer" || paymentType === "bank_transfer"
            ? "https://simulator.sandbox.midtrans.com/"
            : "https://simulator.sandbox.midtrans.com/v2/qris/index"
          : null,
      }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    console.error("create-midtrans-payment fatal error:", err);
    return new Response(
      JSON.stringify({ error: err instanceof Error ? err.message : String(err) }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
