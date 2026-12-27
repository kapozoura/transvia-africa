import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import PinField from "@/components/PinField";
import PrintButton from "@/components/PrintButton";
import { getTr } from "@/lib/langue";
import { LOCALES } from "@/lib/langs";
import { createClient } from "@/lib/supabase/server";
import { payInvoice } from "../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Facture d'entreprise — Transvia Africa" };
type Invoice = { id: string; number: string; month: string; issued_at: string; due_on: string; paid_at: string | null; company: string; rccm: string | null; owner: string; mine: boolean; left: number; lines: { at: string; label: string; amount: number }[] };

export default async function InvoicePage({ params, searchParams }: { params: { id: string }; searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fmtDay, fcfa, note, lang } = getTr();
  const i = (await createClient().rpc("corp_invoice_get", { p_invoice: params.id })).data as Invoice | null;
  if (!i) notFound();
  const total = i.lines.reduce((t, l) => t + Number(l.amount), 0);
  const month = new Date(i.month).toLocaleDateString(LOCALES[lang], { month: "long", year: "numeric", timeZone: "UTC" });
  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2 print:hidden"><Link href="/entreprise" className="text-sm font-semibold underline">{tr("Compte entreprise", "Company account")}</Link><PrintButton label={tr("Imprimer ou enregistrer en PDF", "Print or save as PDF")} /></div>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700 print:hidden">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700 print:hidden">{tx(searchParams.error)}</p>}
      <section className="space-y-4 rounded-xl bg-white p-5 text-sm shadow-sm">
        <div className="flex flex-wrap justify-between gap-4">
          <div><p className="font-extrabold">TRANSVIA AFRICA</p><h1 className="text-xl font-extrabold">{tr("Facture", "Invoice")} {i.number}</h1><p>{tr("Achats de", "Purchases for")} {month}</p></div>
          <div className="sm:text-end"><p className="font-bold">{i.company}</p>{i.rccm && <p>RCCM {i.rccm}</p>}<p>{i.owner}</p></div>
        </div>
        <p>{tr("Émise le", "Issued on")} {fmtDate(i.issued_at)}. {i.paid_at ? <b className="text-green-700">{tr("Payée le", "Paid on")} {fmtDate(i.paid_at)}</b> : <b>{tr("À payer au plus tard le", "To be paid by")} {fmtDay(i.due_on)}</b>}</p>
        <table className="w-full"><thead className="text-xs text-navy/70"><tr><th scope="col" className="py-1 text-start">{tr("Achat", "Purchase")}</th><th scope="col" className="text-end">{tr("Montant", "Amount")}</th></tr></thead>
          <tbody>{i.lines.map((l, n) => <tr key={n} className="border-t"><td className="py-2">{note(l.label)}<span className="block text-xs text-navy/60">{fmtDate(l.at)}</span></td><td className="text-end tabular-nums">{fcfa(l.amount)}</td></tr>)}</tbody>
          <tfoot><tr className="border-t-2 border-navy text-base font-extrabold"><th scope="row" className="py-2 text-start">{tr("Total", "Total")}</th><td className="text-end tabular-nums">{fcfa(total)}</td></tr></tfoot></table>
        <p className="text-xs text-navy/60">{tr("Version de test : aucun paiement réel. Ce document n'est pas une facture fiscale.", "Test version: no real payment. This document is not a tax invoice.")}</p>
      </section>
      {!i.paid_at && i.mine && <form action={payInvoice} className="space-y-3 rounded-xl border-2 border-amber bg-white p-4 text-sm shadow-sm print:hidden"><input type="hidden" name="invoice" value={i.id} /><p className="font-bold">{tr("À payer avec votre Wallet :", "To pay with your Wallet:")} {fcfa(i.left)}</p><PinField /><button className="rounded bg-amber px-5 py-2 font-bold text-navy" type="submit">{tr("Payer la facture", "Pay the invoice")}</button></form>}
    </div>
  );
}
