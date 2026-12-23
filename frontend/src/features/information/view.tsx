import { DeckGallery } from './DeckGallery';
import { Icon } from '../../core/ui/Icon';
import { ruleSections } from './model';
import type { useInformationController } from './controller';
export function InformationView({ goBack }: ReturnType<typeof useInformationController>) {
  return (
    <main className="information-page">
      <button className="settings-back" onClick={goBack}>
        ← Назад
      </button>
      <div className="settings-heading">
        <h1>
          <Icon name="book" /> Информация
        </h1>
        <p>Правила, карты и порядок хода</p>
      </div>
      <DeckGallery />
      <div className="neo-panel information-panel">
        {ruleSections.map((section) => (
          <section key={section.id} id={section.id}>
            <h2>{section.label}</h2>
            <h3>{section.title}</h3>
            {section.paragraphs.map((text) => (
              <p key={text}>{text}</p>
            ))}
            {section.bullets && (
              <ul>
                {section.bullets.map((text) => (
                  <li key={text}>{text}</li>
                ))}
              </ul>
            )}
          </section>
        ))}
      </div>
    </main>
  );
}
