import type { Card, CardType } from './types';
export type RawCard = {
  card_id: number;
  template_id?: number;
  name: string;
  description?: string;
  img_link?: string | null;
  mechanics?: string[];
};
export type Template = {
  id: number;
  name: string;
  description: string;
  img_link: string;
  mechanics: string[];
};
export function asCard(raw: RawCard, templates: Map<number, Template>): Card {
  const template = raw.template_id ? templates.get(raw.template_id) : undefined;
  const mechanics = raw.mechanics ?? template?.mechanics ?? [];
  const unicorn = mechanics.includes('COUNT_AS_UNICORN');
  const stableEffect =
    unicorn || mechanics.includes('PROTECT_STABLE') || mechanics.includes('EXTRA_ACTION');
  const kind: Card['kind'] = mechanics.includes('STEAL_FROM_STABLE')
    ? 'attack'
    : mechanics.includes('DRAW_FROM_DECK')
      ? 'draw'
      : stableEffect
        ? 'stable'
        : 'return';
  const type: CardType = unicorn
    ? raw.name.startsWith('Малыш:')
      ? 'baby_unicorn'
      : mechanics.some((code) => code !== 'COUNT_AS_UNICORN')
        ? 'magic_unicorn'
        : 'basic_unicorn'
    : mechanics.includes('PROTECT_STABLE') || mechanics.includes('EXTRA_ACTION')
      ? 'upgrade'
      : kind === 'attack'
        ? 'spell'
        : kind === 'draw'
          ? 'instant'
          : 'spell';
  return {
    id: String(raw.card_id),
    name: raw.name,
    description: raw.description ?? template?.description ?? '',
    img_link: raw.img_link ?? template?.img_link ?? null,
    kind,
    type,
    effect:
      kind === 'attack'
        ? 'steal'
        : kind === 'draw'
          ? 'cards'
          : mechanics.includes('PROTECT_STABLE')
            ? 'shield'
            : 'star',
    icon: unicorn ? '🦄' : kind === 'attack' ? '⚡' : kind === 'draw' ? '✨' : '📜',
  };
}
