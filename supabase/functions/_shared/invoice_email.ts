// @ts-nocheck -- Runs on Supabase Edge Functions (Deno runtime)
// Shared HTML Invoice Email builder & Email dispatcher (Gmail SMTP / Brevo / Resend) for COFFI
import nodemailer from "npm:nodemailer@6.9.10";

export interface InvoiceItemPayload {
  product_name: string;
  quantity: number;
  unit_price: number;
  subtotal: number;
  notes?: string | null;
}

export interface InvoiceEmailData {
  toEmail: string;
  outletName: string;
  outletAddress?: string;
  invoiceNumber: string;
  queueNumber: string;
  customerName: string;
  orderType: string;
  paymentMethod: string;
  paymentStatus: string;
  createdAtIso: string;
  subtotalAmount: number;
  taxLabel: string;
  taxAmount: number;
  totalAmount: number;
  orderNotes?: string | null;
  items: InvoiceItemPayload[];
}

export const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function formatRupiah(amount: number): string {
  const rounded = Math.round(Number(amount) || 0);
  const abs = Math.abs(rounded)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, ".");
  return `${rounded < 0 ? "-" : ""}Rp ${abs}`;
}

export function formatWibTimestamp(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  try {
    return new Intl.DateTimeFormat("id-ID", {
      timeZone: "Asia/Jakarta",
      day: "2-digit",
      month: "short",
      year: "numeric",
      hour: "2-digit",
      minute: "2-digit",
      hour12: false,
    }).format(date) + " WIB";
  } catch {
    return date.toISOString();
  }
}

export function formatPaymentMethodLabel(method: string): string {
  switch ((method || "").toLowerCase()) {
    case "qris":
    case "cashless":
      return "QRIS (Midtrans)";
    case "transfer":
      return "Transfer Bank (VA Midtrans)";
    case "cash":
      return "Tunai di Kasir";
    default:
      return method || "QRIS";
  }
}

export function formatOrderTypeLabel(orderType: string): string {
  switch ((orderType || "").toLowerCase()) {
    case "takeaway":
      return "Take Away";
    case "delivery":
      return "Delivery";
    default:
      return "Dine In";
  }
}

function escapeHtml(raw: string): string {
  return String(raw || "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

export function buildInvoiceEmailHtml(data: InvoiceEmailData): string {
  const isPaid = (data.paymentStatus || "").toLowerCase() === "paid";
  const statusBadgeBg = isPaid ? "#DCFCE7" : "#FEF3C7";
  const statusBadgeText = isPaid ? "#166534" : "#92400E";
  const statusLabel = isPaid ? "LUNAS" : "MENUNGGU PEMBAYARAN";

  const itemsRows = data.items
    .map((item) => {
      const notesHtml = item.notes && item.notes.trim().length > 0
        ? `<div style="font-size:11px;color:#8C7769;margin-top:2px;">Catatan: ${escapeHtml(item.notes.trim())}</div>`
        : "";
      return `
        <tr>
          <td style="padding:10px 0;border-bottom:1px dashed #EADBCE;vertical-align:top;">
            <div style="font-size:13px;font-weight:700;color:#38220F;">
              ${item.quantity}x ${escapeHtml(item.product_name)}
            </div>
            <div style="font-size:11px;color:#8C7769;">
              @ ${formatRupiah(item.unit_price)}
            </div>
            ${notesHtml}
          </td>
          <td style="padding:10px 0;border-bottom:1px dashed #EADBCE;text-align:right;vertical-align:top;font-size:13px;font-weight:700;color:#38220F;white-space:nowrap;">
            ${formatRupiah(item.subtotal)}
          </td>
        </tr>`;
    })
    .join("");

  const orderNotesBlock = data.orderNotes && data.orderNotes.trim().length > 0
    ? `
      <div style="margin-top:14px;padding:10px 12px;background:#FAF6F2;border:1px solid #EADBCE;border-radius:10px;font-size:12px;color:#5D4037;">
        <strong>Catatan Pesanan:</strong> ${escapeHtml(data.orderNotes.trim())}
      </div>`
    : "";

  const taxRow = data.taxAmount > 0
    ? `
      <tr>
        <td style="padding:4px 0;font-size:13px;color:#8C7769;">${escapeHtml(data.taxLabel || "Pajak")}</td>
        <td style="padding:4px 0;text-align:right;font-size:13px;font-weight:600;color:#5D4037;">${formatRupiah(data.taxAmount)}</td>
      </tr>`
    : "";

  return `<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Invoice ${escapeHtml(data.invoiceNumber)} - ${escapeHtml(data.outletName)}</title>
</head>
<body style="margin:0;padding:24px 12px;background-color:#F7F2EC;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#38220F;">
  <div style="max-width:520px;margin:0 auto;background:#FFFFFF;border-radius:20px;overflow:hidden;border:1px solid #EADBCE;box-shadow:0 6px 24px rgba(56,34,15,0.08);">
    <div style="background:#38220F;padding:24px 24px 20px;text-align:center;color:#FFFFFF;">
      <div style="font-size:22px;font-weight:900;letter-spacing:1.2px;">${escapeHtml(data.outletName)}</div>
      <div style="font-size:12px;color:#E6D5C3;margin-top:4px;">${escapeHtml(data.outletAddress || "Modern Cafe POS & Self-Order")}</div>
      <div style="display:inline-block;margin-top:12px;padding:5px 14px;border-radius:999px;background:${statusBadgeBg};color:${statusBadgeText};font-size:11px;font-weight:800;letter-spacing:0.6px;">
        ${statusLabel}
      </div>
    </div>

    <div style="padding:22px 24px;">
      <div style="text-align:center;margin-bottom:18px;">
        <div style="font-size:11px;font-weight:700;color:#A18A7B;letter-spacing:0.8px;">NOMOR ANTREAN</div>
        <div style="font-size:30px;font-weight:900;color:#38220F;margin-top:2px;">${escapeHtml(data.queueNumber)}</div>
      </div>

      <table width="100%" cellpadding="0" cellspacing="0" style="font-size:12.5px;margin-bottom:16px;background:#FAF6F2;border-radius:12px;padding:12px 14px;border:1px solid #EFE5DA;">
        <tr>
          <td style="padding:3px 0;color:#8C7769;">No. Invoice</td>
          <td style="padding:3px 0;text-align:right;font-weight:700;color:#38220F;">${escapeHtml(data.invoiceNumber)}</td>
        </tr>
        <tr>
          <td style="padding:3px 0;color:#8C7769;">Tanggal</td>
          <td style="padding:3px 0;text-align:right;font-weight:600;color:#38220F;">${escapeHtml(formatWibTimestamp(data.createdAtIso))}</td>
        </tr>
        <tr>
          <td style="padding:3px 0;color:#8C7769;">Pemesan</td>
          <td style="padding:3px 0;text-align:right;font-weight:700;color:#38220F;">${escapeHtml(data.customerName)}</td>
        </tr>
        <tr>
          <td style="padding:3px 0;color:#8C7769;">Tipe Pesanan</td>
          <td style="padding:3px 0;text-align:right;font-weight:600;color:#38220F;">${escapeHtml(formatOrderTypeLabel(data.orderType))}</td>
        </tr>
        <tr>
          <td style="padding:3px 0;color:#8C7769;">Pembayaran</td>
          <td style="padding:3px 0;text-align:right;font-weight:700;color:#38220F;">${escapeHtml(formatPaymentMethodLabel(data.paymentMethod))}</td>
        </tr>
      </table>

      <div style="font-size:11px;font-weight:800;letter-spacing:0.8px;color:#A18A7B;margin-bottom:6px;">RINCIAN PESANAN</div>
      <table width="100%" cellpadding="0" cellspacing="0" style="border-collapse:collapse;">
        ${itemsRows}
      </table>

      ${orderNotesBlock}

      <table width="100%" cellpadding="0" cellspacing="0" style="margin-top:16px;border-top:2px solid #38220F;padding-top:10px;">
        <tr>
          <td style="padding:4px 0;font-size:13px;color:#8C7769;">Subtotal</td>
          <td style="padding:4px 0;text-align:right;font-size:13px;font-weight:600;color:#5D4037;">${formatRupiah(data.subtotalAmount)}</td>
        </tr>
        ${taxRow}
        <tr>
          <td style="padding:8px 0 0;font-size:15px;font-weight:900;color:#38220F;">Total Pembayaran</td>
          <td style="padding:8px 0 0;text-align:right;font-size:17px;font-weight:900;color:#38220F;">${formatRupiah(data.totalAmount)}</td>
        </tr>
      </table>

      <div style="margin-top:22px;padding-top:14px;border-top:1px solid #EFE5DA;text-align:center;font-size:11.5px;color:#8C7769;line-height:1.5;">
        Terima kasih telah memesan di <strong>${escapeHtml(data.outletName)}</strong>!<br/>
        Tunjukkan email ini atau nomor antrean <strong>${escapeHtml(data.queueNumber)}</strong> saat pengambilan pesanan.
      </div>
    </div>
  </div>
</body>
</html>`;
}

export async function dispatchInvoiceEmailViaResend(
  data: InvoiceEmailData,
): Promise<{ sent: boolean; message: string; id?: string }> {
  const recipient = (data.toEmail || "").trim().toLowerCase();
  if (!recipient || !recipient.includes("@") || recipient === "guest@coffi.com") {
    return {
      sent: false,
      message: "Alamat email penerima tidak valid.",
    };
  }

  const html = buildInvoiceEmailHtml(data);
  const subject = `[${data.outletName}] Invoice ${data.invoiceNumber} • Antrean ${data.queueNumber}`;

  // 1. Prefer Direct Gmail SMTP (App Password) — 100% free 500/day to ANY user email, zero domain needed!
  const gmailUser = (Deno.env.get("GMAIL_USER") || "").trim();
  const gmailAppPassword = (Deno.env.get("GMAIL_APP_PASSWORD") || "")
    .replace(/\s+/g, "")
    .trim();

  if (gmailUser && gmailAppPassword) {
    try {
      const transporter = nodemailer.createTransport({
        host: "smtp.gmail.com",
        port: 465,
        secure: true,
        auth: {
          user: gmailUser,
          pass: gmailAppPassword,
        },
      });
      const info = await transporter.sendMail({
        from: `"${data.outletName || "COFFI"}" <${gmailUser}>`,
        to: recipient,
        subject,
        html,
      });
      return {
        sent: true,
        message: `Invoice berhasil dikirim ke ${recipient}`,
        id: info?.messageId,
      };
    } catch (gmailErr) {
      console.error("Gmail SMTP error:", gmailErr);
      return {
        sent: false,
        message: `Gagal kirim email Gmail SMTP: ${gmailErr instanceof Error ? gmailErr.message : String(gmailErr)}`,
      };
    }
  }

  // 2. Fallback to Brevo API when configured
  const brevoApiKey = (Deno.env.get("BREVO_API_KEY") || "").trim();
  const brevoSenderEmail = (Deno.env.get("BREVO_SENDER_EMAIL") || "").trim();
  const brevoSenderName = (
    Deno.env.get("BREVO_SENDER_NAME") || data.outletName || "COFFI"
  ).trim();

  if (brevoApiKey && brevoSenderEmail) {
    const brevoRes = await fetch("https://api.brevo.com/v3/smtp/email", {
      method: "POST",
      headers: {
        "api-key": brevoApiKey,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify({
        sender: {
          name: brevoSenderName,
          email: brevoSenderEmail,
        },
        to: [
          {
            email: recipient,
            name: data.customerName || "Pelanggan",
          },
        ],
        subject,
        htmlContent: html,
      }),
    });

    const brevoText = await brevoRes.text();
    if (!brevoRes.ok) {
      console.error("Brevo email error:", brevoRes.status, brevoText);
      return {
        sent: false,
        message: `Gagal kirim email Brevo (${brevoRes.status}): ${brevoText}`,
      };
    }

    try {
      const parsed = JSON.parse(brevoText);
      return {
        sent: true,
        message: `Invoice berhasil dikirim ke ${recipient}`,
        id: parsed?.messageId,
      };
    } catch {
      return {
        sent: true,
        message: `Invoice berhasil dikirim ke ${recipient}`,
      };
    }
  }

  // 2. Fallback to Resend API
  const apiKey = (Deno.env.get("RESEND_API_KEY") || "").trim();
  const fromEmail = (
    Deno.env.get("RESEND_FROM_EMAIL") || "COFFI <onboarding@resend.dev>"
  ).trim();

  if (!apiKey) {
    return {
      sent: false,
      message:
        "BREVO_API_KEY / RESEND_API_KEY belum dikonfigurasi di Supabase Edge Function Secrets.",
    };
  }

  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      from: fromEmail,
      to: [recipient],
      subject,
      html,
    }),
  });

  const bodyText = await res.text();
  if (!res.ok) {
    console.error("Resend email error:", res.status, bodyText);
    return {
      sent: false,
      message: `Gagal kirim email Resend (${res.status}): ${bodyText}`,
    };
  }

  try {
    const parsed = JSON.parse(bodyText);
    return {
      sent: true,
      message: `Invoice berhasil dikirim ke ${recipient}`,
      id: parsed?.id,
    };
  } catch {
    return {
      sent: true,
      message: `Invoice berhasil dikirim ke ${recipient}`,
    };
  }
}
