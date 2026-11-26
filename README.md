# Terraform Workshops 1–3

Emre Can Yüksel, Abdelrahman Salama | AWS Academy Learner Lab

Repository: https://github.com/abdel-sa/terraform-3-

## Inhalt

| Ordner | Workshop | Inhalt |
|---|---|---|
| `ws1/` | Workshop 1 | EC2-Instanz mit Apache in der Default VPC |
| `ws2/` | Workshop 2 | Gleicher Webserver, aber in eigener VPC mit Elastic IP |
| `ws3/` | Workshop 3 | Zwei Webserver hinter einem Application Load Balancer, Ausführung über GitHub Actions |
| `.github/workflows/` | Workshop 3 | Workflows für Apply und Destroy (manuell gestartet) |

## Workshop 3: Ablauf

1. Learner Lab starten, unter „AWS Details“ die Zugangsdaten anzeigen.
2. Die drei Werte als Repository Secrets eintragen (Settings → Secrets and variables → Actions):
   `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`.
   Die Learner-Lab-Daten laufen nach jeder Session ab und müssen dann neu eingetragen werden.
3. Actions → „Terraform Apply“ → „Run workflow“. Der Workflow legt bei Bedarf den S3-Bucket für den State an, führt `init`, `plan` und `apply` aus und gibt am Ende die DNS-Adresse des Load Balancers aus.
4. Die DNS-Adresse im Browser öffnen. Beim Neuladen antwortet abwechselnd „Server 1“ und „Server 2“.
5. Actions → „Terraform Destroy“ → „Run workflow“ löscht alles wieder.

## Warum braucht man bei CI/CD Terraform Cloud oder ein anderes Backend?

Terraform merkt sich im State-File, welche Ressourcen es erstellt hat. Ohne Backend liegt diese Datei lokal im Arbeitsordner. Bei CI/CD läuft aber jeder Workflow auf einem neuen, leeren Runner, der nach dem Lauf gelöscht wird. Der State aus dem Apply-Lauf wäre also danach weg.

Das hätte mehrere Folgen:

- Der Destroy-Workflow wüsste nicht, was gelöscht werden soll, weil er den State nicht kennt. Die Ressourcen blieben in AWS stehen und würden weiter Budget verbrauchen.
- Ein zweiter Apply-Lauf würde alles noch einmal erstellen wollen. Das führt zu Duplikaten oder zu Fehlern, weil Namen wie `ws3-alb` schon vergeben sind.
- Wenn mehrere Personen oder Läufe gleichzeitig arbeiten, können sie sich gegenseitig den State überschreiben.

Ein Remote-Backend (Terraform Cloud, ein S3-Bucket usw.) speichert den State zentral, sodass jeder Lauf denselben Stand sieht. Dazu kommt Locking: Solange ein Lauf arbeitet, ist der State gesperrt und ein zweiter Lauf muss warten. Bei S3 mit Versionierung kann man außerdem auf eine ältere Version des State zurückgehen. Terraform Cloud bietet darüber hinaus eine Weboberfläche, Verlauf der Läufe und die Verwaltung von Variablen und Secrets.

In diesem Projekt nutzen wir ein S3-Backend. Der Bucket heißt `tf-state-abdel-sa-<Konto-ID>`, der State liegt unter `ws3/terraform.tfstate`, Locking läuft über `use_lockfile`.
