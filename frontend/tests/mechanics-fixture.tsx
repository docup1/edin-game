import { useState } from 'react';
import { createRoot } from 'react-dom/client';
import { CardBrowser } from '../src/features/game/components/CardBrowser';
import { MechanicReference } from '../src/features/information/MechanicReference';
import { DeckGallery } from '../src/features/information/DeckGallery';
import { GameChoicePrompt } from '../src/features/live/GameChoice';
import { PreferencesProvider } from '../src/core/settings/preferences';
import type { Card } from '../src/core/api/types';
import '../src/core/styles/globals.css';

const cards: Card[] = [
  { id: '1', name: 'Искра', description: 'При входе возьмите карту.', type: 'magic_unicorn',
    kind: 'draw', icon: '1F3B4', img_link: 'starter://7',
    mechanics: ['COUNT_AS_UNICORN', 'TRIGGER_ON_ENTER_STABLE', 'DRAW_FROM_DECK'],
    effectProgram: [{ code: 'TRIGGER_ON_ENTER_STABLE', effect: { code: 'DRAW_FROM_DECK', count: 2 } }] },
  { id: '2', name: 'Енот', description: 'Украдите карту соперника.', type: 'spell',
    kind: 'attack', icon: '1F99D', mechanics: ['STEAL_FROM_STABLE'], img_link: 'starter://8' },
  { id: '3', name: 'Пустая', description: '', type: 'spell', kind: 'return', icon: '2B50' },
];
function Fixture() {
  const [selected, setSelected] = useState('');
  if (new URLSearchParams(location.search).has('targets')) {
    const players = [
      { id: '101', name: 'Радуга', handCount: 4, stable: [cards[0]] },
      { id: '102', name: 'Луна', handCount: 3, stable: [] },
    ];
    const profiles = new Map(players.map((p) => [Number(p.id), { id: Number(p.id), name: p.name, avatar: null }]));
    return <><GameChoicePrompt
      choice={{ kind: 'player_card', waiting_for: 100, deadline: new Date(Date.now() + 180000).toISOString(),
        players: players.map((p) => ({ id: Number(p.id), label: p.name })), options: [{ id: 1, label: 'Искра', owner: 101, card: null }] }}
      gameId={1} profiles={profiles} players={players} selfId={100} templates={new Map()} busy={false}
      onChoose={(id) => setSelected(String(id))}
    /><output aria-label="Результат выбора">{selected}</output></>;
  }
  if (new URLSearchParams(location.search).has('deck')) return <main className="information-page"><DeckGallery /></main>;
  return new URLSearchParams(location.search).has('rules')
    ? <main className="information-panel"><MechanicReference /></main>
    : <><CardBrowser title="Проверка выбора" cards={cards} mode="select" onSelect={(card) => setSelected(card.name)} />
        <output aria-label="Результат выбора">{selected}</output></>;
}
createRoot(document.getElementById('root')!).render(<PreferencesProvider><Fixture /></PreferencesProvider>);
