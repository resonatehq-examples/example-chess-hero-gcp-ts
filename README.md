<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/banner-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="./assets/banner-light.png">
    <img alt="Chess Hero on GCP — Resonate example" src="./assets/banner-dark.png">
  </picture>
</p>

# Chess Hero — Resonate on GCP with live browser output

A perpetual chess game, played by two AI opponents, running as a **single durable Resonate workflow** on Google Cloud Functions Gen 2. Move-by-move state is written to Firestore; the browser subscribes directly and renders the game live. No SSE gateway, no long-lived service on the worker side.

This example is the end-to-end companion to:

- [`resonate-gcp-deployments-typescript`](https://github.com/resonatehq/resonate-skills/blob/main/resonate-gcp-deployments-typescript/SKILL.md) — worker on Cloud Functions
- [`resonate-server-deployment-cloud-run`](https://github.com/resonatehq/resonate-skills/blob/main/resonate-server-deployment-cloud-run/SKILL.md) — Resonate Server on Cloud Run + Cloud SQL

## Behind the scenes

The workflow is an infinite loop of `compute move → write state → sleep 4.5s`. On every `ctx.sleep`, the Cloud Function tears down — the server holds the workflow's state and re-invokes the function after the delay. Scaling is true zero-to-N.

```ts
export function* playGame(ctx: Context): Generator<any, void, any> {
  while (true) {
    const game = new Chess();
    yield* ctx.run(writeState, buildState(game, undefined, 0));
    while (!game.isGameOver()) {
      const uci = yield* ctx.run(computeMove, game.fen(), levelFor(game));
      const move = applyUciMove(game, uci);
      yield* ctx.run(writeState, buildState(game, move, ++moveCount));
      yield* ctx.sleep(MOVE_DELAY_MS);
    }
    yield* ctx.sleep(GAME_PAUSE_MS);
  }
}
```

Because every side effect is wrapped in `ctx.run`, the function can be killed between any two steps and Resonate resumes cleanly.

The **state bus pattern** is what makes this fit serverless: the worker publishes state to Firestore (`chess/live`), and the browser uses Firebase JS SDK `onSnapshot` to subscribe. The browser never talks to the worker directly.

```
   browser ──(onSnapshot)──▶ Firestore ◀──(setDoc)── Cloud Function
                                                           │
                                                           ▼
                                                      Cloud Run
                                                      Resonate Server
                                                           │
                                                           ▼
                                                      Cloud SQL
```

## Prerequisites

- A GCP project you can spend $5–10/mo on (Cloud Run min-instance, Cloud SQL f1-micro, Firestore free tier covers the rest)
- `gcloud` CLI authenticated for that project
- The Resonate CLI: `brew install resonatehq/tap/resonate` or download from [github.com/resonatehq/resonate/releases](https://github.com/resonatehq/resonate/releases)
- Node.js ≥ 20

## Running it

```bash
export GCP_PROJECT_ID=your-project
export GCP_REGION=us-central1
export PG_USER=resonate
export PG_PASSWORD=$(openssl rand -hex 16)
export PG_DATABASE=resonate

git clone https://github.com/resonatehq-examples/example-chess-hero-gcp-ts
cd example-chess-hero-gcp-ts
npm install

# 1. Provision Cloud SQL + Firestore
./scripts/bootstrap.sh

# 2. Deploy the Resonate server (Cloud Run + Cloud SQL)
./scripts/deploy-server.sh
#    prints: Server ready at https://resonate-server-....run.app
export RESONATE_SERVER_URL=https://resonate-server-....run.app

# 3. Deploy the worker (Cloud Function)
./scripts/deploy-worker.sh
#    prints: a resonate invoke command — run it to start the game.

# 4. Apply Firestore rules (world-readable chess/live, no browser writes)
gcloud firestore rules deploy scripts/firestore.rules --project "$GCP_PROJECT_ID"
```

## Watching the game

Edit `web/index.html` and fill in `firebaseConfig` (project ID + web API key from [console.firebase.google.com](https://console.firebase.google.com) → Project settings → General → Your apps → Web). Then:

```bash
npx http-server web -p 8000
open http://localhost:8000
```

The page subscribes to `chess/live` and rerenders on every move.

## How much does it cost?

With `--min-instances=1` on Cloud Run and a db-f1-micro Cloud SQL instance:

- Cloud Run: ~$6/mo (min-instance) + per-request (negligible)
- Cloud SQL: ~$9/mo (f1-micro zonal)
- Cloud Functions: free tier covers 2M invocations/mo (chess-hero uses ~20K/mo)
- Firestore: free tier covers the doc reads + one write per 4.5s

To get it under $5, drop `--min-instances=0` — the first poll after a quiet period will take a second to warm up.

## Key files

| Path | What it is |
|---|---|
| `src/index.ts` | Resonate registration + `handlerHttp()` export |
| `src/workflow.ts` | The `playGame` generator + `computeMove` / `writeState` activities |
| `web/index.html` | Browser subscriber (plain HTML + Firebase JS SDK) |
| `scripts/bootstrap.sh` | Enables APIs, creates Cloud SQL + Firestore |
| `scripts/deploy-server.sh` | Cloud Run deploy of `resonatehq/resonate` |
| `scripts/deploy-worker.sh` | Cloud Functions Gen 2 deploy of the worker |
| `scripts/firestore.rules` | World-read / worker-only-write |

## Known gaps

- The Postgres password is visible in the Cloud Run revision config. Production deployments should use a Secret-Manager-wrapper entrypoint — see the [Cloud Run server skill](https://github.com/resonatehq/resonate-skills/blob/main/resonate-server-deployment-cloud-run/SKILL.md#step-4--move-the-postgres-url-into-secret-manager-recommended).
- The server is unauthenticated; URL is the only secret. Before anything resembling production, wire up JWT auth — again, see the skill above.
- The browser renders FEN text and move metadata, not a board. Drop in [chessboard.js](https://chessboardjs.com) if you want the pretty version.

## License

Apache-2.0
