// Icônes dessinées pour Transvia, au trait, 24 × 24.
const PATHS: Record<string, React.ReactNode> = {
  covoiturage: <><path d="M4 16v-3l2-5h9l3 5h2v3h-2M8 16h7" /><circle cx="6.5" cy="16.5" r="1.8" /><circle cx="16.5" cy="16.5" r="1.8" /><path d="M10.5 8v5M5 13h13" /></>,
  autocar: <><rect x="4" y="4" width="16" height="13" rx="2" /><path d="M4 11h16M12 4v7M7 14h.01M17 14h.01M7 17v3M17 17v3" /></>,
  vtc: <><path d="M12 21s6-5.6 6-11a6 6 0 0 0-12 0c0 5.400 6 11 6 11Z" /><path d="M9.500 10.500l1-2h3l1 2v1.500h-5Z" /></>,
  colis: <><path d="M4 8l8-4 8 4v8l-8 4-8-4Z" /><path d="M4 8l8 4 8-4M12 12v8M8 6l8 4" /></>,
  fret: <><path d="M2 6h12v10H2ZM14 10h4l3 3v3h-7" /><circle cx="6.500" cy="17.500" r="1.800" /><circle cx="17" cy="17.500" r="1.800" /></>,
  location: <><circle cx="8" cy="12" r="4" /><path d="M12 12h9M18 12v3M21 12v2" /><path d="M8 12h.01" /></>,
  transports: <><path d="M5 20V6M5 6h9l-2 2.500 2 2.500H5" /><circle cx="17" cy="16" r="4" /><path d="M17 14v2l1.500 1" /></>,
  suivi: <><circle cx="6" cy="18" r="2" /><circle cx="18" cy="6" r="2" /><path d="M8 18h7a3 3 0 0 0 0-6H9a3 3 0 0 1 0-6h7" /></>,
  entreprise: <><path d="M5 20V5h9v15M14 10h5v10M3 20h18M8 9h3M8 13h3M8 17h3" /></>,
  avantages: <><path d="M12 4l2.400 4.900 5.400.800-3.900 3.800.900 5.400L12 16.400 7.200 18.900l.900-5.400L4.200 9.700l5.400-.800Z" /></>,
  accueil: <><path d="M4 11l8-7 8 7v9h-5v-6H9v6H4Z" /></>,
  recherche: <><circle cx="11" cy="11" r="6" /><path d="M20 20l-4.500-4.500" /></>,
  voyages: <><path d="M5 5h14v4a3 3 0 0 0 0 6v4H5v-4a3 3 0 0 0 0-6Z" /><path d="M13 8v1M13 11.500v1M13 15v1" /></>,
  wallet: <><path d="M4 7h14a2 2 0 0 1 2 2v9H4ZM4 7l11-3v3" /><path d="M16 13h.01" /></>,
  compte: <><circle cx="12" cy="8" r="4" /><path d="M4 20c1-4 4-6 8-6s7 2 8 6" /></>,
  alertes: <><path d="M6 16v-5a6 6 0 0 1 12 0v5l1.5 2h-15Z" /><path d="M10 20.500h4" /></>,
  menu: <path d="M4 7h16M4 12h16M4 17h16" />,
};
export default function Icon({ name, size = 24 }: { name: string; size?: number }) {
  return <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.800" strokeLinecap="round" strokeLinejoin="round" className="shrink-0">{PATHS[name]}</svg>;
}
export const ServiceBadge = ({ name, color, size = 40 }: { name: string; color: string; size?: number }) => (
  <span className="flex shrink-0 items-center justify-center rounded-xl text-white" style={{ background: color, width: size, height: size }}><Icon name={name} size={Math.round(size * 0.6)} /></span>
);
