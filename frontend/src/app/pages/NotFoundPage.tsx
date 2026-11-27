import { Link } from 'react-router';

export function NotFoundPage() {
  return (
    <section className="grid justify-items-start gap-4 rounded-base border-2 border-border bg-secondary-background p-8 shadow-shadow">
      <p className="text-sm font-medium">404</p>
      <h1 className="text-3xl">Такой страницы нет</h1>
      <Link
        className="inline-flex min-h-11 items-center rounded-base border-2 border-border bg-main px-4 py-2 font-medium text-main-foreground shadow-shadow focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
        to="/"
      >
        К открытым партиям
      </Link>
    </section>
  );
}
