import { useState } from 'react';
import { AssetIcon, Icon } from '../../../core/ui/Icon';
import { cardTypeLabels, type Card } from '../model';
import { getMechanic } from '../../../core/mechanics/catalog.mjs';

// The two axes follow the names in db/data/10_card_templates.sql.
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
const typeIcons: Record<Card['type'], string> = {
  baby_unicorn: '1F984', basic_unicorn: '1F40E', magic_unicorn: '1F9D9',
  spell: '1FA84', downgrade: '2B07', upgrade: '2B06', instant: '26A1',
};

export function starterNumber(link?: string | null) {
  const match = /^(?:legacy-)?starter:\/\/([1-9]\d?|100)$/.exec(link ?? '');
  return match ? Number(match[1]) : 0;
}

function StarterArt({ number, card }: { number: number; card: Card }) {
  const [failedIllustration, setFailedIllustration] = useState<number | null>(null);
  const baby = number <= 6;
  const portrait = baby ? number : 7 + ((number - 7) % 10);
  const scene = baby ? nursery[number - 1] : scenes[Math.floor((number - 7) / 10)];
  const motif = baby ? babies[number - 1] : scene;
  const effect = card.effect ?? 'star';
  const symbolCard = ['spell', 'upgrade', 'downgrade', 'instant'].includes(card.type);
  const illustration = symbolCard && number >= 41 && card.img_link?.startsWith('starter://')
    && failedIllustration !== number ? '/art/cards/' + number + '.webp' : null;
  const firstEffect = card.effectProgram?.[0];
  const symbolCode = card.type === 'downgrade'
    ? firstEffect?.effect?.code ?? firstEffect?.code
    : firstEffect?.code;
  const symbol = getMechanic(symbolCode ?? '')?.icon ?? '2B50';
  return (
    <span className="printed-card">
      <i className="type-band"><AssetIcon code={typeIcons[card.type]} className="card-type-icon" /> {cardTypeLabels[card.type]}</i>
      <i className="print-title">{card.name}</i>
      <i className="starter-art" style={illustration ? undefined : { backgroundImage: 'url(/art/' + scene + '.webp)' }}>
        {illustration ? <img
          className="card-illustration"
          loading="lazy"
          decoding="async"
          src={illustration}
          alt=""
          draggable={false}
          onError={() => setFailedIllustration(number)}
        /> : symbolCard ? <span className="card-symbol"><AssetIcon code={symbol} /></span> : <img
          className="sticker"
          src={'/art/' + (portrait === 9 ? 'edin' : portrait) + '.webp'}
          alt=""
          draggable={false}
        />}
        {!illustration && <>
          <img className="motif" src={'/art/motifs/' + motif + '.svg'} alt="" draggable={false} />
          <b data-effect={effect}><Icon name={effect} /></b>
        </>}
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
        <span className="card-placeholder"><AssetIcon code={card.icon} /></span>
      )}
    </span>
  );
}
