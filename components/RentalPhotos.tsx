import RentalPhotoAdd from "@/components/RentalPhotoAdd";
import { removeRentalPhoto } from "@/app/location/actions";

export type RentalPhoto = { id: string; ref: string; place: string; by_owner: boolean; created_at: string };

// Photos d'une annonce ou d'un état des lieux, en vignettes. « add » : à quoi rattacher une nouvelle photo.
export default function RentalPhotos({ photos, alt, add, step, removable, title, en = false }: { photos: RentalPhoto[]; alt: string; add?: string; step?: string; removable?: "loueur" | "admin"; title?: string; en?: boolean }) {
  if (photos.length === 0 && !add) return null;
  return (
    <div className="space-y-1 text-sm">
      {title && <p className="font-semibold">{title}{photos.length > 0 ? ` (${photos.length})` : ""}</p>}
      {photos.length > 0 && (
        <ul className="flex gap-2 overflow-x-auto pb-1">
          {photos.map((p, i) => (
            <li key={p.id} className="shrink-0 space-y-1">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <a href={`/location/photo/${p.id}`} target="_blank" rel="noreferrer"><img src={`/location/photo/${p.id}`} alt={`${alt}, photo ${i + 1}`} loading="lazy" width={144} height={108} className="h-[108px] w-36 rounded bg-sand object-cover" /></a>
              {p.place !== "annonce" && <p className="text-xs">{p.by_owner ? (en ? "By the owner" : "Par le loueur") : (en ? "By the renter" : "Par le locataire")}</p>}
              {removable && <form action={removeRentalPhoto}><input type="hidden" name="photo" value={p.id} /><input type="hidden" name="from" value={removable} /><button className="text-xs font-semibold underline" type="submit">{en ? "Remove" : "Retirer"}</button></form>}
            </li>
          ))}
        </ul>
      )}
      {add && <RentalPhotoAdd target={add} step={step} en={en} />}
    </div>
  );
}
