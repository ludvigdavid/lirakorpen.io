// Prefilled Swish payments to a private Swish number.
// No merchant agreement is needed, but the app cannot see whether the
// payment went through: the organiser marks it paid.
//
// Both formats below are the ones the Swish app reads for prefilled
// payments. Test on real phones before relying on them.

export function normaliseSwishNumber(raw: string): string {
  const digits = raw.replace(/[^\d+]/g, "");
  if (digits.startsWith("+46")) return "0" + digits.slice(3);
  if (digits.startsWith("46") && digits.length === 11) return "0" + digits.slice(2);
  return digits;
}

export function isValidSwishNumber(raw: string): boolean {
  const n = normaliseSwishNumber(raw);
  // Private numbers are Swedish mobiles (07x, 10 digits); 123-numbers are businesses.
  return /^07\d{8}$/.test(n) || /^123\d{7}$/.test(n);
}

/** Message shown on the organiser's Swish statement. Max 50 characters. */
export function swishMessage(gameCode: string, playerName: string): string {
  const name = playerName.replace(/[^\p{L}\p{N} .-]/gu, "").trim();
  return `${gameCode.toUpperCase()} ${name}`.slice(0, 50);
}

/** Opens the Swish app on the phone with payee, amount and message filled in. */
export function swishAppLink(payee: string, amount: number, message: string): string {
  const data = {
    version: 1,
    payee: { value: normaliseSwishNumber(payee) },
    amount: { value: amount },
    message: { value: message, editable: false },
  };
  return `swish://payment?data=${encodeURIComponent(JSON.stringify(data))}`;
}

/** Text to encode in a QR code that the Swish app scans as a prefilled payment. */
export function swishQrPayload(payee: string, amount: number, message: string): string {
  // C<payee>;<amount>;<message>;<editable mask>. Mask 0 = nothing editable.
  const safe = message.replace(/;/g, " ");
  return `C${normaliseSwishNumber(payee)};${amount};${safe};0`;
}
