// Numéro ivoirien à 10 chiffres : indicatif 225 pour WhatsApp.
export const waNumber = (p: string) => (/^0\d{9}$/.test(p) ? `225${p}` : p.replace(/^\+|^00/, ""));
export const waLink = (phone: string, text: string) => `https://wa.me/${waNumber(phone)}?text=${encodeURIComponent(text)}`;
export const smsLink = (phone: string, text: string) => `sms:${phone}?body=${encodeURIComponent(text)}`;
