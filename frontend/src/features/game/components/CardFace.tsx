import { useState } from 'react';
import { Icon } from '../../../core/ui/Icon';
import { cardTypeLabels, type Card } from '../model';

// The two axes follow the names in db/11_starter_catalog.sql.
const scenes = [
  'dawn',
  'cloud',
  'garden',
  'comet',
  'stream',
  'magic',
  'friend',
  'dream',
  'rainbow',
  'meadow',
];
const babies = ['spark', 'rainbow', 'star', 'cloud', 'dream', 'candy'];
const nursery = ['dawn', 'rainbow', 'comet', 'cloud', 'dream', 'friend'];

export function starterNumber(link?: string | null) {
  const match = /^starter:\/\/([1-9]\d?|100)$/.exec(link ?? '');
  return match ? Number(match[1]) : 0;
}

function StarterArt({ number, card }: { number: number; card: Card }) {
  const baby = number <= 6;
  const portrait = baby ? number : 7 + ((number - 7) % 10);
  const scene = baby ? nursery[number - 1] : scenes[Math.floor((number - 7) / 10)];
  const motif = baby ? babies[number - 1] : scene;
  const effect = card.effect ?? 'star';
  return (
    <span className="printed-card">
      <i className="type-band">{cardTypeLabels[card.type]}</i>
      <i className="print-title">{card.name}</i>
      <i className="starter-art" style={{ backgroundImage: 'url(/art/' + scene + '.webp)' }}>
        <img
          className="sticker"
          src={'/art/' + (portrait === 9 ? 'edin' : portrait) + '.webp'}
          alt=""
          draggable={false}
        />
        <img className="motif" src={'/art/motifs/' + motif + '.svg'} alt="" draggable={false} />
        <b data-effect={effect}>
          <Icon name={effect} />
        </b>
      </i>
      <i className="print-effect">{card.description}</i>
    </span>
  );
}

export function CardFace({ card }: { card: Card }) {
  const [failedUrl, setFailedUrl] = useState<string | null>(null);
  const number = starterNumber(card.img_link);
  const image =
    card.img_link && !card.img_link.startsWith('starter://') && card.img_link !== failedUrl
      ? card.img_link
      : null;
  return (
    <span className="card-art" aria-hidden="true">
      {number ? (
        <StarterArt number={number} card={card} />
      ) : image ? (
        <img src={image} alt="" draggable={false} onError={() => setFailedUrl(image)} />
      ) : (
        <span className="card-placeholder">{card.icon}</span>
      )}
    </span>
  );
}
