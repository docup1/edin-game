import assert from "node:assert/strict";
import test from "node:test";
import {
  formatProfileGameDate,
  profileGameDate,
  profileGameResultLabel,
  profileGameStatusLabel,
} from "../frontend/src/app/profile-game-policy.mjs";

test("waiting and active profile games have distinct status labels", () => {
  assert.equal(profileGameStatusLabel({ status: "waiting" }), "Ожидание игроков");
  assert.equal(profileGameStatusLabel({ status: "playing" }), "Игра идёт");
});

test("timeout history distinguishes a removed player while the match continues", () => {
  assert.equal(
    profileGameResultLabel({ result: "disqualified", status: "playing" }),
    "Дисквалификация · партия продолжается",
  );
  assert.equal(
    profileGameResultLabel({ result: "disqualified", status: "completed" }),
    "Дисквалификация",
  );
});

test("legacy profile entries omit unknown or invalid dates", () => {
  assert.equal(formatProfileGameDate(null), null);
  assert.equal(formatProfileGameDate("not-a-date"), null);
  assert.ok(formatProfileGameDate("2026-12-12T12:00:00Z"));
});

test("a disqualification displays its own date even after the match finishes", () => {
  const personalResult = profileGameDate({
    result: "disqualified",
    status: "completed",
    started_at: "2026-12-12T10:00:00.000Z",
    disqualified_at: "2026-12-12T10:05:00.000Z",
    finished_at: "2026-12-12T10:15:00.000Z",
  });
  assert.deepEqual(personalResult, {
    value: "2026-12-12T10:05:00.000Z",
    label: "Выбыли",
  });
});

test("an unknown finish date never falls back to the match start date", () => {
  assert.deepEqual(
    profileGameDate({
      result: "loss",
      status: "completed",
      started_at: "2026-12-12T10:00:00.000Z",
      disqualified_at: null,
      finished_at: null,
    }),
    { value: null, label: "Завершена" },
  );
});
