import { Resonate } from "@resonatehq/gcp";
import { playGame } from "./workflow";

const resonate = new Resonate();

resonate.register("playGame", playGame);

export const handler = resonate.handlerHttp();
