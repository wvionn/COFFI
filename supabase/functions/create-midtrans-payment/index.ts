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

function getMidtransBaseUrl(): string {
  const isProd =
    (Deno.env.get("MIDTRANS_IS_PRODUCTION") || "false").toLowerCase() === "true";
  return isProd
    ? "https://api.midtrans.com/v2"
    : "https://api.sandbox.midtrans.com/v2";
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

function getWibTodayParts(): { ymd: string; dateCode: string } {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Jakarta",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date());
  const y = parts.find((p) => p.type === "year")?.value || "2026";
  const m = parts.find((p) => p.type === "month")?.value || "01";
  const d = parts.find((p) => p.type === "day")?.value || "01";
  return { ymd: `${y}-${m}-${d}`, dateCode: `${y}${m}${d}` };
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
    queue_number: makeQueueNumber(invoiceNumber, orderRow.queue_number),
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

  // Update payment status to paid
  const payUpdate: Record<string, unknown> = {
    payment_status: "paid",
    paid_at: nowIso,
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
        paid_at: nowIso,
        reference_number: midtransOrderId,
      })
      .eq("order_id", orderId);
  }

  // Auto-promote order from menunggu_validasi -> pending so Kitchen KDS processes it immediately
  const { data: orderRow } = await supabase
    .from("orders")
    .select("*")
    .eq("id", orderId)
    .maybeSingle();

  const currentStatus = String(orderRow?.status || "").trim().toLowerCase();
  if (
    currentStatus === "menunggu_validasi" ||
    currentStatus === "waiting_validation" ||
    currentStatus === "pending"
  ) {
    await updateOrderStatusSafe(supabase, orderId, "diproses", nowIso);
  }

  // Never send a broken Rp 0 / empty receipt email if the order row does not exist in DB
  if (!orderRow) {
    return {
      emailSent: false,
      emailMessage: "Data pesanan belum tersinkron di database, pengiriman email dilewati.",
    };
  }

  // Send invoice email once if not already sent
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

  // Fallback 1: check profiles.email by customer_id
  if (!targetEmail && orderRow?.customer_id) {
    const { data: prof } = await supabase
      .from("profiles")
      .select("email")
      .eq("id", orderRow.customer_id)
      .maybeSingle();
    const profEmail = String(prof?.email || "").trim();
    if (profEmail.includes("@") && !isDummyDemoEmail(profEmail)) {
      targetEmail = profEmail;
    }
  }

  // Fallback 2: check Supabase Auth user email by customer_id
  if (!targetEmail && orderRow?.customer_id) {
    try {
      const { data: authUserRes } = await supabase.auth.admin.getUserById(
        String(orderRow.customer_id),
      );
      const authEmail = String(authUserRes?.user?.email || "").trim();
      if (authEmail.includes("@") && !isDummyDemoEmail(authEmail)) {
        targetEmail = authEmail;
      }
    } catch (_) {}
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
    orderRow.invoice_number || orderRow.order_number || midtransOrderId,
  );
  const subtotalAmount = Number(orderRow.subtotal_amount ?? orderRow.subtotal ?? 0);
  const taxAmount = Number(orderRow.tax_amount ?? orderRow.tax ?? 0);
  const totalAmount = Number(orderRow.total_amount ?? subtotalAmount + taxAmount);
  if (totalAmount <= 0) {
    return {
      emailSent: false,
      emailMessage: "Total pembayaran tidak valid, pengiriman email dilewati.",
    };
  }

  // Atomically claim invoice_emailed_at BEFORE firing background SMTP to prevent duplicate emails
  if (existingPay) {
    const { data: claimedRows } = await supabase
      .from("payments")
      .update({ invoice_emailed_at: nowIso })
      .eq("order_id", orderId)
      .is("invoice_emailed_at", null)
      .select("id");
    if (!claimedRows || claimedRows.length === 0) {
      return { emailSent: true, emailMessage: "Invoice sudah terkirim sebelumnya." };
    }
  }

  const outletName = String(storeRow?.outlet_name || "COFFI Bekasi");
  const taxLabel = String(
    orderRow.tax_label ||
      (storeRow?.tax_label
        ? `${storeRow.tax_label} (${storeRow.tax_rate ?? 11}%)`
        : "Pajak"),
  );

  const sendEmailTask = (async () => {
    try {
      const emailRes = await dispatchInvoiceEmailViaResend({
        toEmail: targetEmail,
        outletName,
        invoiceNumber,
        queueNumber: makeQueueNumber(invoiceNumber, orderRow.queue_number),
        customerName: String(orderRow.customer_name || "Pelanggan"),
        orderType: String(orderRow.order_type || "dine_in"),
        paymentMethod: String(existingPay?.payment_method || "qris"),
        paymentStatus: "paid",
        createdAtIso: String(orderRow.created_at || nowIso),
        subtotalAmount,
        taxLabel,
        taxAmount,
        totalAmount,
        orderNotes: orderRow.notes ? String(orderRow.notes) : null,
        items,
      });

      if (!emailRes.sent && existingPay) {
        await supabase
          .from("payments")
          .update({ invoice_emailed_at: null })
          .eq("order_id", orderId);
      }
      return emailRes;
    } catch (bgErr) {
      console.error("Background invoice email error:", bgErr);
      if (existingPay) {
        await supabase
          .from("payments")
          .update({ invoice_emailed_at: null })
          .eq("order_id", orderId);
      }
      return { sent: false, message: String(bgErr) };
    }
  })();

  // Run SMTP dispatch in background via EdgeRuntime.waitUntil so check_status responds in <500ms!
  if (typeof EdgeRuntime !== "undefined" && typeof EdgeRuntime.waitUntil === "function") {
    EdgeRuntime.waitUntil(sendEmailTask);
    return {
      emailSent: true,
      emailMessage: `Receipt sedang dikirim ke ${targetEmail}`,
    };
  }

  const emailRes = await sendEmailTask;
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
    // ACTION 0: NEXT DAILY QUEUE NUMBER (RESETS TO #01 EVERY DAY WIB)
    // ------------------------------------------------------------------
    if (action === "next_daily_queue") {
      const { ymd, dateCode } = getWibTodayParts();
      let nextQueue = 1;
      let resolvedDateCode = dateCode;

      // 1. Prefer atomic DB RPC if migration has been applied
      try {
        const { data: rpcData, error: rpcErr } = await supabase.rpc(
          "next_daily_queue_number",
        );
        if (!rpcErr && rpcData) {
          const row = Array.isArray(rpcData) ? rpcData[0] : rpcData;
          const q = Number(row?.queue_number);
          if (Number.isFinite(q) && q > 0) {
            nextQueue = Math.floor(q);
            if (row?.date_code) resolvedDateCode = String(row.date_code);
            return new Response(
              JSON.stringify({
                queue_number: nextQueue,
                date_code: resolvedDateCode,
                invoice_number: `INV/${resolvedDateCode}/${String(nextQueue).padStart(4, "0")}`,
                source: "rpc",
              }),
              {
                status: 200,
                headers: { ...corsHeaders, "Content-Type": "application/json" },
              },
            );
          }
        }
      } catch (_) {}

      // 2. Fallback (works immediately without SQL): count ALL orders created today in WIB
      const startOfDayWib = `${ymd}T00:00:00+07:00`;
      const { data: todayOrders } = await supabase
        .from("orders")
        .select("id, invoice_number, order_number, queue_number")
        .gte("created_at", startOfDayWib);

      const rows = (todayOrders || []) as Array<Record<string, unknown>>;
      const existingInvoices = new Set<string>();
      let maxQueue = 0;
      for (const r of rows) {
        const inv = String(r.invoice_number || r.order_number || "").trim();
        if (inv) existingInvoices.add(inv);
        const q = Number(r.queue_number);
        if (Number.isFinite(q) && q > maxQueue) {
          maxQueue = Math.floor(q);
        }
      }

      nextQueue = Math.max(rows.length, maxQueue) + 1;
      let candidateInvoice = `INV/${resolvedDateCode}/${String(nextQueue).padStart(4, "0")}`;
      let bump = 0;
      while (existingInvoices.has(candidateInvoice) && bump < 50) {
        bump++;
        candidateInvoice = `INV/${resolvedDateCode}/${String(nextQueue + bump).padStart(4, "0")}`;
      }
      if (bump > 0) {
        nextQueue = nextQueue + bump;
      }

      return new Response(
        JSON.stringify({
          queue_number: nextQueue,
          date_code: resolvedDateCode,
          invoice_number: candidateInvoice,
          source: "daily_count",
        }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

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

      return new Response(
        JSON.stringify({
          ...existingSummary,
          is_paid: true,
          payment_status: "paid",
          is_validated: true,
          is_cancelled: existingSummary.is_cancelled,
          wallet_name: walletName,
          paid_at: new Date().toISOString(),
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

    // Fetch authoritative order, items, product catalog prices & tax config from DB
    const [
      { data: dbOrderRow },
      { data: dbOrderItems },
      { data: dbProducts },
      { data: dbStoreRow },
    ] = await Promise.all([
      supabase.from("orders").select("*").eq("id", orderId).maybeSingle(),
      supabase.from("order_items").select("*").eq("order_id", orderId),
      supabase.from("products").select("id, name, price"),
      supabase.from("store_settings").select("*").limit(1).maybeSingle(),
    ]);

    const productCatalog = new Map<string, { name: string; price: number }>();
    for (const p of (dbProducts || []) as Array<Record<string, unknown>>) {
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

    // Reconcile DB order total if client-submitted total differed from server calculation
    if (
      dbOrderRow &&
      Math.round(Number(dbOrderRow.total_amount || 0)) !== grossAmount
    ) {
      const { error: syncTotalErr } = await supabase
        .from("orders")
        .update({
          subtotal_amount: verifiedSubtotal,
          tax_amount: taxAmount,
          total_amount: grossAmount,
        })
        .eq("id", orderId);
      if (syncTotalErr) {
        await supabase
          .from("orders")
          .update({
            subtotal: verifiedSubtotal,
            tax: taxAmount,
            total_amount: grossAmount,
          })
          .eq("id", orderId);
      }
    }

    // Check existing payment row first to avoid duplicate Midtrans charges & HTTP 409 conflicts
    const { data: existingChargeRows } = await supabase
      .from("payments")
      .select("*")
      .eq("order_id", orderId)
      .limit(1);
    const existingChargeRow = existingChargeRows?.[0] ?? null;

    if (
      existingChargeRow &&
      String(existingChargeRow.payment_status || "").toLowerCase() === "paid"
    ) {
      // Self-heal any previously paid order whose status got stuck on menunggu_validasi
      const { data: stuckOrder } = await supabase
        .from("orders")
        .select("status")
        .eq("id", orderId)
        .maybeSingle();
      const stuckStatus = String(stuckOrder?.status || "").trim().toLowerCase();
      if (
        stuckStatus === "menunggu_validasi" ||
        stuckStatus === "waiting_validation"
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
    const existingHasPayload = wantsTransfer
      ? Boolean(existingChargeRow?.va_number)
      : Boolean(existingChargeRow?.qr_string || existingChargeRow?.qr_url);
    const existingExpiryMs = existingChargeRow?.expires_at
      ? Date.parse(String(existingChargeRow.expires_at))
      : NaN;
    const existingStillValid =
      !Number.isNaN(existingExpiryMs) && existingExpiryMs > Date.now() + 60_000;

    if (
      existingChargeRow &&
      String(existingChargeRow.payment_status || "").toLowerCase() === "pending" &&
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
          qr_string: existingChargeRow.qr_string || null,
          qr_url: existingChargeRow.qr_url || null,
          va_number: existingChargeRow.va_number || null,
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
    const qrUrl = qrAction?.url || null;
    const qrString = chargeJson?.qr_string ? String(chargeJson.qr_string) : null;

    let vaNumber: string | null = null;
    let resolvedBank: string | null = null;
    if (Array.isArray(chargeJson?.va_numbers) && chargeJson.va_numbers.length > 0) {
      vaNumber = String(chargeJson.va_numbers[0].va_number || "");
      resolvedBank = String(chargeJson.va_numbers[0].bank || bank).toUpperCase();
    } else if (chargeJson?.bill_key) {
      vaNumber = `${chargeJson.biller_code || ""} ${chargeJson.bill_key}`.trim();
      resolvedBank = "MANDIRI";
    } else if (chargeJson?.permata_va_number) {
      vaNumber = String(chargeJson.permata_va_number);
      resolvedBank = "PERMATA";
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

    // Self-heal: if client order push failed (e.g. duplicate invoice_number), ensure order & order_items exist before payments insert
    if (!dbOrderRow) {
      const fallbackInv =
        invoiceNumber || `INV/${new Date().toISOString().slice(0, 10).replace(/-/g, "")}/${String(Date.now() % 9000 + 1000)}`;
      const uniqueInv = `${fallbackInv}-${orderId.slice(0, 4).toUpperCase()}`;
      const baseOrderInsert: Record<string, unknown> = {
        id: orderId,
        invoice_number: fallbackInv,
        order_type: "dine_in",
        customer_name: customerName || "Pelanggan",
        ...(customerEmail.includes("@") ? { customer_email: customerEmail } : {}),
        status: "menunggu_validasi",
        subtotal_amount: verifiedSubtotal > 0 ? verifiedSubtotal : grossAmount - taxAmount,
        tax_amount: taxAmount,
        total_amount: grossAmount,
      };
      const { error: healErr } = await supabase
        .from("orders")
        .upsert(baseOrderInsert);
      if (healErr) {
        await supabase.from("orders").upsert({
          ...baseOrderInsert,
          invoice_number: uniqueInv,
        });
      }
      if (rawItems.length > 0) {
        const healedItems = rawItems.map((it) => ({
          order_id: orderId,
          product_id: it.product_id || null,
          product_name: String(it.product_name || "Menu COFFI"),
          quantity: Math.max(1, Math.round(Number(it.quantity) || 1)),
          unit_price: Math.max(0, Math.round(Number(it.unit_price) || 0)),
          subtotal: Math.max(
            0,
            Math.round(
              Number(it.subtotal) ||
                (Number(it.quantity) || 1) * (Number(it.unit_price) || 0),
            ),
          ),
          notes: it.notes ? String(it.notes) : null,
        }));
        await supabase.from("order_items").insert(healedItems);
      }
    } else if (customerEmail.includes("@")) {
      await supabase
        .from("orders")
        .update({ customer_email: customerEmail })
        .eq("id", orderId);
    }

    const paymentMetaUpdate: Record<string, unknown> = {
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

    const { data: existingPayRows } = await supabase
      .from("payments")
      .select("id")
      .eq("order_id", orderId)
      .limit(1);
    const existingPayRow = existingPayRows?.[0] ?? null;

    if (existingPayRow?.id) {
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
      const normalizedMethod =
        paymentType === "transfer" || paymentType === "bank_transfer"
          ? "transfer"
          : "qris";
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

    const sandboxScanUrl = isSandbox
      ? await buildSandboxScanUrl(supabaseUrl, orderId, serverKey)
      : null;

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
