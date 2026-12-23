import { mechanics } from '../../core/mechanics/catalog.mjs';
import { AssetIcon } from '../../core/ui/Icon';

export function MechanicReference() {
  return (
    <section id="mechanics">
      <h2>Справочник механик</h2>
      <p>Значки на карте помогают узнать, как работает её эффект.</p>
      <div className="mechanic-reference">
        {mechanics.map((mechanic) => (
          <article key={mechanic.code}>
            <h3><AssetIcon code={mechanic.icon} /> {mechanic.name}</h3>
            <p>{mechanic.rule}</p>
            <p><strong>Пример</strong> {mechanic.example}</p>
          </article>
        ))}
      </div>
    </section>
  );
}
