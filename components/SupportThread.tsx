import { getTr } from "@/lib/langue";
import { closeTicket, replyTicket } from "@/app/aide/actions";
import { BUG_LEVELS, SUPPORT_CATEGORIES, SUPPORT_STATUS } from "@/lib/roles";

export type Ticket = { id: string; ref: string; profile_id: string | null; contact_name: string; contact: string | null; category: string; service_ref: string | null; level: string | null; page: string | null; device: string | null; shot_path: string | null;
  status: string; support_messages: { id: number; from_team: boolean; body: string; at: string }[] };
export const TICKET_COLUMNS = "id, ref, profile_id, contact_name, contact, category, service_ref, level, page, device, shot_path, status, support_messages(id, from_team, body, at)";

export default function SupportThread({ ticket: t, admin = false }: { ticket: Ticket; admin?: boolean }) {
  const { tr, tx, fmtDate } = getTr();
  const messages = [...(t.support_messages ?? [])].sort((a, b) => a.id - b.id);
  return (
    <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <p className="font-bold">{tx(SUPPORT_CATEGORIES[t.category])} <span className="text-sm font-normal">· {t.ref}{t.service_ref ? ` ${tr("· concerne", "· about")} ${t.service_ref}` : ""}</span></p>
        <p className="text-sm font-semibold">{admin && t.status === "ouverte" ? tr("À traiter", "To process") : tx(SUPPORT_STATUS[t.status])}</p>
      </div>
      {admin && <p className="text-sm">{tr("De", "From")} <b>{t.contact_name}</b>{t.profile_id ? "" : <>{tr(", sans compte. À contacter :", ", no account. To contact:")} <b>{t.contact}</b></>}</p>}
      {(t.level || t.shot_path) && <p className="flex flex-wrap gap-x-3 gap-y-1 text-sm">{t.level && <b className={t.level === "bloque" ? "text-red-700" : ""}>{tx(BUG_LEVELS[t.level])}</b>}{t.page && <span>{tr("Page :", "Page:")} <bdi>{t.page}</bdi></span>}{t.device && <span><bdi>{t.device}</bdi></span>}{t.shot_path && <a href={`/aide/capture/${t.id}`} target="_blank" rel="noreferrer" className="font-semibold underline">{tr("Voir la capture d'écran", "View the screenshot")}</a>}</p>}
      <ol className="space-y-2">
        {messages.map((m) => (
          <li key={m.id} className={`max-w-[85%] whitespace-pre-wrap break-words rounded-xl p-3 text-sm ${m.from_team === admin ? "ms-auto bg-amber/20" : "bg-sand"}`}>
            <span className="block text-xs text-navy/70">{m.from_team ? tr("Équipe Transvia", "Transvia team") : admin ? t.contact_name : tr("Vous", "You")}, {fmtDate(m.at)}</span>{m.body}
          </li>
        ))}
      </ol>
      {t.status !== "fermee" && (
        <div className="space-y-2">
          {(!admin || t.profile_id) && (
            <form action={replyTicket} className="space-y-2">
              <input type="hidden" name="ticket" value={t.id} /><input type="hidden" name="from" value={admin ? "admin" : "aide"} />
              <textarea name="message" required minLength={2} maxLength={2000} rows={2} aria-label={tr("Votre message", "Your message")} placeholder={tr("Votre message", "Your message")} className="w-full rounded border px-3 py-2" />
              <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Répondre", "Reply")}</button>
            </form>
          )}
          <form action={closeTicket}><input type="hidden" name="ticket" value={t.id} /><input type="hidden" name="from" value={admin ? "admin" : "aide"} /><button className="text-sm font-semibold underline" type="submit">{tr("Marquer comme terminée", "Mark as done")}</button></form>
        </div>
      )}
    </section>
  );
}
