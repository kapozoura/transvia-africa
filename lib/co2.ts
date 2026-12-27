// CO2 évité par un passager de covoiturage : il n'a pas pris sa propre voiture.
// 218 g de CO2e par km pour une voiture à essence, valeur de l'ADEME (fabrication et carburant).
export const co2Saved = (km: number, seats = 1) => Math.round(km * seats * 0.218);
