import { useId, useState } from 'react';
import { ruleSections } from './model';
export function RulesContent() {
  const [index, setIndex] = useState(0);
  const ids = useId();
  const rule = ruleSections[index];
  return (
    <div className="rules-content">
      <div
        className="rules-tabs"
        role="tablist"
        tabIndex={-1}
        aria-label="Разделы правил"
        onKeyDown={(e) => {
          if (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
          e.preventDefault();
          const next =
            (index + (e.key === 'ArrowRight' ? 1 : -1) + ruleSections.length) % ruleSections.length;
          setIndex(next);
          document.getElementById(`${ids}-tab-${next}`)?.focus();
        }}
      >
        {ruleSections.map((section, i) => (
          <button
            key={section.id}
            id={`${ids}-tab-${i}`}
            role="tab"
            aria-selected={i === index}
            aria-controls={`${ids}-panel`}
            tabIndex={i === index ? 0 : -1}
            onClick={() => setIndex(i)}
          >
            {section.label}
          </button>
        ))}
      </div>
      <section
        id={`${ids}-panel`}
        role="tabpanel"
        aria-labelledby={`${ids}-tab-${index}`}
        className="rules-panel"
      >
        <h3>{rule.title}</h3>
        {rule.paragraphs.map((text) => (
          <p key={text}>{text}</p>
        ))}
        {rule.bullets && (
          <ul>
            {rule.bullets.map((text) => (
              <li key={text}>{text}</li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
