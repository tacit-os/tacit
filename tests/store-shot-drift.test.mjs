// When the developer's site replaces a screenshot the store chose for an issue spread (VLC's 922dfd57 is gone from
// Arch's catalogue), the spread falls back to the first screenshot without cropping a different picture with the old
// one's crop (stored.py issue(), shot_for(); tests/lib/store_cases.py shot-drift).
import { spawnSync } from "child_process";
import { dirname, join } from "path";
import { fileURLToPath } from "url";
import { check, done, tree } from "./lib/check.mjs";

const lib = join(dirname(fileURLToPath(import.meta.url)), "lib");
const r = spawnSync("python3", ["-I", join(lib, "store_cases.py"), tree, "shot-drift"], { encoding: "utf8" });
if (r.status !== 0) throw new Error(r.stderr);
const seen = JSON.parse(r.stdout.trim().split("\n").pop());

console.log("== the issue's spread when its chosen screenshot is no longer in the catalogue (stored.py)");
check("a stale shot falls back to the first screenshot without the old crop", seen.stale === "59f0e7a7-2560.jpg", JSON.stringify(seen));
check("when the chosen shot is still there, its crop is applied to it",
  seen.exact === "7b1a64c9-2560.jpg-cropped" && seen.cover === seen.exact, JSON.stringify(seen));
done();
