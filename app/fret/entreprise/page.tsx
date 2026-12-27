import { redirect } from "next/navigation";

// Le compte entreprise est commun à tous les services depuis le lot 19.
export default function FretCompanyPage() {
  redirect("/entreprise");
}
