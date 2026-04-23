import type { Context } from "@resonatehq/sdk";
import { Chess, type Move } from "chess.js";
// @ts-expect-error — js-chess-engine has no types
import { aiMove } from "js-chess-engine";
import { Firestore } from "@google-cloud/firestore";

// Module scope so the client is reused across warm function invocations.
// Initializing inside the generator would reconnect on every replay.
const firestore = new Firestore({ ignoreUndefinedProperties: true });
const liveDoc = firestore.collection("chess").doc("live");

const MOVE_DELAY_MS = 4500;
const GAME_PAUSE_MS = 6000;

// Asymmetric skill levels: white (3) plays stronger than black (1) for
// visual interest. js-chess-engine levels run 0 (random) to 4 (tactical).
const WHITE_LEVEL = 3;
const BLACK_LEVEL = 1;

function buildState(
  game: Chess,
  lastMove: Move | undefined,
  moveCount: number,
): Record<string, unknown> {
  const state: Record<string, unknown> = {
    fen: game.fen(),
    turn: game.turn(),
    moveCount,
    isCheck: game.isCheck(),
    isCheckmate: game.isCheckmate(),
    isStalemate: game.isStalemate(),
    isDraw: game.isDraw(),
    isGameOver: game.isGameOver(),
    updatedAt: Date.now(),
  };
  if (lastMove) {
    const m: Record<string, string> = { from: lastMove.from, to: lastMove.to };
    if (lastMove.captured) m.captured = lastMove.captured;
    state.lastMove = m;
  }
  if (game.isCheckmate()) {
    state.result = game.turn() === "w" ? "black" : "white";
  } else if (game.isDraw() || game.isStalemate()) {
    state.result = "draw";
  }
  return state;
}

async function computeMove(
  _ctx: Context,
  fen: string,
  level: number,
): Promise<string> {
  const move = aiMove(fen, level) as Record<string, string>;
  const [from, to] = Object.entries(move)[0];
  return `${from.toLowerCase()}${to.toLowerCase()}`;
}

async function writeState(
  _ctx: Context,
  state: Record<string, unknown>,
): Promise<void> {
  const clean = JSON.parse(JSON.stringify(state));
  await liveDoc.set(clean);
}

function applyUciMove(game: Chess, uci: string): Move {
  const from = uci.slice(0, 2);
  const to = uci.slice(2, 4);
  const promotion = uci.length > 4 ? uci[4] : undefined;
  const move = game.move({ from, to, promotion });
  if (!move) throw new Error(`Invalid move: ${uci} in position ${game.fen()}`);
  return move;
}

// A perpetual chess game.
//
// Each iteration of the inner loop is one move:
//   1. compute the move (ctx.run -> activity runs in a fresh function invocation)
//   2. apply it locally (pure — safe to replay)
//   3. publish the new state to Firestore (ctx.run)
//   4. sleep — the function tears down; the server resumes us after the delay
//
// Because every side effect goes through ctx.run, the function can be killed
// between any two steps and Resonate will resume with the same inputs.
export function* playGame(ctx: Context): Generator<any, void, any> {
  while (true) {
    const game = new Chess();
    let moveCount = 0;

    yield* ctx.run(writeState, buildState(game, undefined, moveCount));

    while (!game.isGameOver()) {
      const level = game.turn() === "w" ? WHITE_LEVEL : BLACK_LEVEL;
      const uci: string = yield* ctx.run(computeMove, game.fen(), level);
      const move = applyUciMove(game, uci);
      moveCount++;

      yield* ctx.run(writeState, buildState(game, move, moveCount));
      yield* ctx.sleep(MOVE_DELAY_MS);
    }

    yield* ctx.sleep(GAME_PAUSE_MS);
  }
}
