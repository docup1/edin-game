const icons = {
  play: '25B6', book: '1F4DA', settings: '2699', search: '1F50E',
  profile: '1F464', menu: '1F4CB', discard: '1F5D1', cards: '1F3B4',
  shield: '1F6E1', steal: '1F99D', star: '2B50', lock: '1F512',
  plus: '2795', back: '2B05', next: '27A1', close: '274C',
  up: '2B06', down: '2B07',
} as const;

export function AssetIcon({ code, className = '' }: { code: string; className?: string }) {
  return <img
    className={`edin-icon ${className}`}
    src={`/icons/openmoji/${code}.svg`}
    alt=""
    aria-hidden="true"
    draggable={false}
  />;
}

export function Icon({ name }: { name: keyof typeof icons }) {
  return <AssetIcon code={icons[name]} />;
}
