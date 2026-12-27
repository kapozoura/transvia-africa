import type { Config } from "tailwindcss";

const config: Config = {
  content: ["./app/**/*.{ts,tsx}", "./components/**/*.{ts,tsx}", "./lib/**/*.ts"],
  theme: {
    extend: {
      // Le plus petit texte passe de 12 à 13 px.
      fontSize: { xs: ["0.8125rem", "1.15rem"] },
      colors: { navy: "#12213B", amber: "#F6A61B", sand: "#F7F4EE" },
    },
  },
  plugins: [],
};
export default config;
