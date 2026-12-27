"use client";

import { useEffect, useRef, useState } from "react";
import { useTr } from "@/components/Langue";

type Detector = { detect: (source: HTMLVideoElement) => Promise<{ rawValue: string }[]> };
type DetectorClass = new (options: { formats: string[] }) => Detector;

// Lecture par la caméra quand le navigateur sait lire un QR code (Chrome sur Android).
// Ailleurs, l'appareil photo du téléphone ouvre directement la page de contrôle.
const TARGETS = {
  billet: { pattern: /[?&]b=([0-9A-F]{16})(?:&|$)/i, url: "/autocar/controle?b=", title: ["Scanner un billet", "Scan a ticket"], wrong: ["Ce QR code n'est pas un billet Transvia.", "This QR code is not a Transvia ticket."], manual: ["la référence du billet", "the ticket reference"] },
  colis: { pattern: /[?&]c=(TVC-[0-9A-Z]{6}(?:#[0-9]{6})?)(?:&|$)/i, url: "/colis/scan?c=", title: ["Scanner une étiquette de colis ou le QR code du destinataire", "Scan a parcel label or the recipient's QR code"], wrong: ["Ce QR code n'est pas un colis Transvia.", "This QR code is not a Transvia parcel."], manual: ["le code TVC du colis", "the TVC parcel code"] },
  titre: { pattern: /[?&]c=([0-9]{8})(?:&|$)/, url: "/transports/controle?c=", title: ["Scanner un titre de transport", "Scan a transport ticket"], wrong: ["Ce QR code n'est pas un titre de transport Transvia.", "This QR code is not a Transvia transport ticket."], manual: ["le code à 8 chiffres", "the 8-digit code"] },
  bagage: { pattern: /[?&]c=(TVG-[0-9A-F]{8})(?:&|$)/i, url: "/autocar/bagages?c=", title: ["Scanner l'étiquette d'un bagage", "Scan a bag label"], wrong: ["Ce QR code n'est pas un bagage Transvia.", "This QR code is not a Transvia bag."], manual: ["le code TVG du bagage", "the TVG bag code"] },
  covoiturage: { pattern: /[?&](b=[0-9a-f-]{36}&c=[0-9]{6})(?:&|$)/i, url: "/covoiturage/embarquement?", title: ["Scanner un passager", "Scan a passenger"], wrong: ["Ce QR code n'est pas une réservation de covoiturage.", "This QR code is not a carpool booking."], manual: ["le code du passager", "the passenger's code"] },
};

export default function TicketScanner({ kind = "billet" }: { kind?: keyof typeof TARGETS }) {
  const { tr } = useTr();
  const say = ([fr, e]: string[]) => tr(fr, e);
  const target = TARGETS[kind];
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
          const code = found[0]?.rawValue.match(target.pattern)?.[1];
          if (code) { window.location.href = `${target.url}${code}`; return; }
          setError(found.length > 0 ? say(target.wrong) : "");
          timer = setTimeout(look, 300);
        };
        void look();
      } catch {
        if (!stopped) { setError(`${tr("Caméra refusée ou indisponible : autorisez-la, ou saisissez", "Camera blocked or unavailable: allow it, or enter")} ${say(target.manual)}.`); setState("ready"); }
      }
    })();
    return () => { stopped = true; clearTimeout(timer); stream?.getTracks().forEach((t) => t.stop()); };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- la langue ne change pas pendant la lecture
  }, [state, target]);

  return (
    <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
      <h2 className="font-bold">{say(target.title)}</h2>
      {state === "none" && <p className="text-sm">{tr("Ouvrez l'appareil photo de votre téléphone et visez le QR code : la page de contrôle s'ouvre toute seule.", "Open your phone's camera and point it at the QR code: the check page opens by itself.")}</p>}
      {state === "ready" && <button type="button" onClick={() => { setError(""); setState("on"); }} className="w-full rounded bg-amber px-4 py-3 font-bold text-navy">{tr("Ouvrir la caméra", "Open the camera")}</button>}
      {state === "on" && <><video ref={video} playsInline muted className="aspect-square w-full max-w-sm rounded bg-black object-cover" /><button type="button" onClick={() => setState("ready")} className="font-semibold underline">{tr("Fermer la caméra", "Close the camera")}</button></>}
      {error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
    </section>
  );
}
