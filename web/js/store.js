// What the page knows about the server, shared by all pages.
export const store = { game: { power: "off", players: [], slots: 8 }, campaigns: [], settings: {} };

export const campaignOf = map => store.campaigns.find(c => c.chapters.some(ch => ch.map === map));
export const chapterOf = map => campaignOf(map)?.chapters.find(ch => ch.map === map);

export function placeName(map) {
  const c = campaignOf(map);
  return c ? `${c.title}, ${chapterOf(map).name}` : map;
}
export function interrupts() {
  const n = store.game.players.length;
  return n === 1 ? "1 person is playing and will be interrupted." : `${n} people are playing and will be interrupted.`;
}
