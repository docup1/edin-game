import { DeckGallery } from './DeckGallery';
import { Icon } from '../../core/ui/Icon';
import { ruleSections } from './model';
import type { useInformationController } from './controller';
import { MechanicReference } from './MechanicReference';
export function InformationView({ goBack }: ReturnType<typeof useInformationController>) {
  return (
    <main className="information-page">
      <button className="settings-back" onClick={goBack}>
        <Icon name="back" /> Назад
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
        <MechanicReference />
        <p className="icon-credits">
          Иконки <a href="https://openmoji.org/">OpenMoji</a> ·{' '}
          <a href="https://creativecommons.org/licenses/by-sa/4.0/">CC BY-SA 4.0</a>
        </p>
      </div>
    </main>
  );
}
