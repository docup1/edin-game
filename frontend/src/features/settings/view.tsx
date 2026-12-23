import { Icon } from '../../core/ui/Icon';
import { useNavigate } from 'react-router';
import { sections } from './model';
import type { useSettingsController } from './controller';
export function SettingsView({ settings, toggle }: ReturnType<typeof useSettingsController>) {
  const navigate = useNavigate();
  return (
    <main className="settings-page">
      <button
        className="settings-back"
        onClick={() => (window.history.state?.idx > 0 ? navigate(-1) : navigate('/'))}
      >
        <Icon name="back" /> Назад
      </button>
      <div className="settings-heading">
        <h1>
          <Icon name="settings" /> Настройки
        </h1>
        <p>Параметры отображения и доступности на этом устройстве.</p>
      </div>
      <div className="neo-panel settings-panel">
        {sections.map((section) => (
          <section className="settings-section" key={section.title}>
            <h2>{section.title}</h2>
            {section.options.map((option) => (
              <label className="settings-row" key={option.key}>
                <span>{option.label}</span>
                <input
                  type="checkbox"
                  role="switch"
                  checked={settings[option.key]}
                  aria-checked={settings[option.key]}
                  onChange={() => toggle(option.key)}
                />
              </label>
            ))}
          </section>
        ))}
      </div>
    </main>
  );
}
