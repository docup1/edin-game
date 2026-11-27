import { Link } from 'react-router';
export function ResourceNotFound() {
  return (
    <main className="page">
      <section className="neo-panel">
        <h1>Партия не найдена</h1>
        <p>Возможно, она была отменена или ссылка устарела.</p>
        <Link className="neo-button primary" to="/games">
          К поиску игр
        </Link>
      </section>
    </main>
  );
}
