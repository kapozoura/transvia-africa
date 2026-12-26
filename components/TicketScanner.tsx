"use client";

import { useEffect, useRef, useState } from "react";

type Detector = { detect: (source: HTMLVideoElement) => Promise<{ rawValue: string }[]> };
type DetectorClass = new (options: { formats: string[] }) => Detector;

// Lecture par la caméra quand le navigateur sait lire un QR code (Chrome sur Android).
// Ailleurs, l'appareil photo du téléphone ouvre directement la page de contrôle.
export default function TicketScanner() {
  const video = useRef<HTMLVideoElement>(null);
  const [state, setState] = useState<"unknown" | "none" | "ready" | "on">("unknown");
  const [error, setError] = useState("");

  useEffect(() => { setState("BarcodeDetector" in window && Boolean(navigator.mediaDevices) ? "ready" : "none"); }, []);
  useEffect(() => {
    if (state !== "on") return;
    let stream: MediaStream | null = null;
    let timer: ReturnType<typeof setTimeout>;
    let stopped = false;
    (async () => {
      try {
        stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: "environment" } });
        if (stopped || !video.current) return stream.getTracks().forEach((t) => t.stop());
        video.current.srcObject = stream;
        await video.current.play();
        const detector = new (window as unknown as { BarcodeDetector: DetectorClass }).BarcodeDetector({ formats: ["qr_code"] });
        const look = async () => {
          if (stopped || !video.current) return;
          const found = await detector.detect(video.current).catch(() => []);
          const code = found[0]?.rawValue.match(/[?&]b=([0-9A-F]{16})(?:&|$)/i)?.[1];
          if (code) { window.location.href = `/autocar/controle?b=${code}`; return; }
          setError(found.length > 0 ? "Ce QR code n'est pas un billet Transvia." : "");
          timer = setTimeout(look, 300);
        };
        void look();
      } catch {
        if (!stopped) { setError("Caméra refusée ou indisponible : autorisez-la, ou saisissez la référence du billet."); setState("ready"); }
      }
    })();
    return () => { stopped = true; clearTimeout(timer); stream?.getTracks().forEach((t) => t.stop()); };
  }, [state]);

  return (
    <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
      <h2 className="font-bold">Scanner un billet</h2>
      {state === "none" && <p className="text-sm">Ouvrez l&apos;appareil photo de votre téléphone et visez le QR code : la page de contrôle s&apos;ouvre toute seule.</p>}
      {state === "ready" && <button type="button" onClick={() => { setError(""); setState("on"); }} className="w-full rounded bg-amber px-4 py-3 font-bold text-navy">Ouvrir la caméra</button>}
      {state === "on" && <><video ref={video} playsInline muted className="aspect-square w-full max-w-sm rounded bg-black object-cover" /><button type="button" onClick={() => setState("ready")} className="font-semibold underline">Fermer la caméra</button></>}
      {error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
    </section>
  );
}
