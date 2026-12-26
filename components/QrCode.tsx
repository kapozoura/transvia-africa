import { qrMatrix } from "@/lib/qr";

export default function QrCode({ text, label }: { text: string; label: string }) {
  const m = qrMatrix(text);
  const n = m.length + 8; // marge blanche de 4 modules, nécessaire à la lecture
  const path = m.flatMap((row, r) => row.flatMap((on, c) => (on ? [`M${c + 4} ${r + 4}h1v1h-1z`] : []))).join("");
  return (
    <svg viewBox={`0 0 ${n} ${n}`} role="img" aria-label={label} shapeRendering="crispEdges" className="h-auto w-full max-w-[260px]">
      <rect width={n} height={n} fill="#fff" /><path d={path} fill="#000" />
    </svg>
  );
}
