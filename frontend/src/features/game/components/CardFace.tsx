import { useState } from 'react';
import type { Card } from '../model';
export function CardFace({ card }: { card: Card }) {
  const [failedUrl, setFailedUrl] = useState<string | null>(null);
  const image =
    card.img_link && !card.img_link.startsWith('starter://') && card.img_link !== failedUrl
      ? card.img_link
      : null;
  return (
    <span className="card-art" aria-hidden="true">
      {image ? (
        <img src={image} alt="" draggable={false} onError={() => setFailedUrl(image)} />
      ) : (
        <span className="card-placeholder">{card.icon}</span>
      )}
    </span>
  );
}
