// Self-hosted woff2 — converted from @datum-cloud/datum-ui v1.2.0 TTFs (see app/styles/fonts/).
// Vite content-hashes the file into /id/assets/AllianceNo1-Regular-[hash].woff2.
import appearanceScript from "./appearance.js?raw";
import { ClientHintCheck } from "./components/misc/client-hints";
import allianceFontRegularUrl from "./styles/fonts/AllianceNo1-Regular.woff2?url";
import "./styles/root.css";
import "./styles/edin.css";
import { AuthPage, AuthLink, AuthNavigationLoading } from "@/components/edin/auth-page";
import { RouteGatedRybbitAnalytics, resolveRybbitSiteId } from "@/modules/analytics/rybbit";
import { MaxMindTracker } from "@/modules/fraud/maxmind-tracker";
import { env } from "@/server/infra/env.server";
import { cspNonceContext } from "@/shared/load-context";
import { useEffect } from "react";
import {
  Links,
  Meta,
  Outlet,
  Scripts,
  ScrollRestoration,
  type LoaderFunctionArgs,
  type LinksFunction,
  useRouteLoaderData,
  useRouteError,
  isRouteErrorResponse,
  type RouterContextProvider,
} from "react-router";

// Preload Alliance No1 Regular — primary body font (--font-sans in datum-ui alpha theme).
// Eliminates FOIT and reduces LCP by starting the woff2 fetch in parallel with CSS parsing.
// crossOrigin='anonymous' is required by the font preload spec for cross-origin resources.
export const links: LinksFunction = () => [
  {
    rel: "preload",
    href: allianceFontRegularUrl,
    as: "font",
    type: "font/woff2",
    crossOrigin: "anonymous",
  },
];

export function loader({ context }: LoaderFunctionArgs & { context: RouterContextProvider }) {
  // Thread the per-request CSP nonce into the route data so Layout can pass it to
  // <Scripts nonce> / <ScrollRestoration nonce> / renderToPipeableStream.
  // In dev mode the nonce is undefined (Hono uses 'unsafe-inline' instead of NONCE).
  return {
    cspNonce: context.get(cspNonceContext),
    rybbitSiteId: resolveRybbitSiteId(env.RYBBIT_SITE_ID),
    rybbitTag: env.RYBBIT_TAG,
    maxmindAccountId: env.MAXMIND_ACCOUNT_ID ?? "",
  };
}

export function Layout({ children }: { children: React.ReactNode }) {
  // useRouteLoaderData is safe here even for error renders — returns undefined when
  // the root loader didn't run (e.g. thrown response before loader completed).
  const data = useRouteLoaderData<typeof loader>("root");
  return (
    <html lang="ru" suppressHydrationWarning>
      <head>
        <meta charSet="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="robots" content="noindex, nofollow" />

        <link rel="icon" href="/id/images/edin.webp" type="image/webp" />

        <ClientHintCheck nonce={data?.cspNonce} />

        <Meta />
        <Links />
        <script
          nonce={data?.cspNonce}
          dangerouslySetInnerHTML={{
            __html: `try { var p = JSON.parse(localStorage.getItem('edin-game-preferences') || '{}'); document.documentElement.classList.toggle('dark', p.dark === true); } catch (_) {}`,
          }}
        />

        {/* Loads only on terminal, credential-free pages (see analytics-routes.ts). */}
        <RouteGatedRybbitAnalytics
          siteId={data?.rybbitSiteId}
          tag={data?.rybbitTag}
          nonce={data?.cspNonce}
        />
        <script nonce={data?.cspNonce} dangerouslySetInnerHTML={{ __html: appearanceScript }} />
      </head>
      <body>
        {children}
        <ScrollRestoration nonce={data?.cspNonce} />
        <Scripts nonce={data?.cspNonce} />
      </body>
    </html>
  );
}

export default function App() {
  const data = useRouteLoaderData<typeof loader>("root");

  // Hydration marker: lets e2e tests wait until React has attached its handlers
  // before interacting with forms. With the conform adapter the forms submit
  // natively even pre-hydration (progressive enhancement), but client-side
  // validation/state only runs once hydrated. html[data-hydrated] flips only client-side.
  useEffect(() => {
    document.documentElement.dataset.hydrated = "true";
  }, []);

  return (
    <>
      <MaxMindTracker accountId={data?.maxmindAccountId ?? ""} />
      <Outlet />
      <AuthNavigationLoading />
    </>
  );
}

// Pure presentational view — unit-testable without router context.
// Always shows the generic fallback from authErrorMessage(undefined); raw error text is
// NEVER reflected into the DOM (no branching on error contents).
export function ErrorView() {
  return (
    <AuthPage title="Не удалось продолжить" description="Попробуйте войти снова.">
      <AuthLink to="/login">Вернуться ко входу</AuthLink>
    </AuthPage>
  );
}

// App-wide error boundary. Every route inherits this when a loader,
// action, or render throws — replacing React Router's unstyled default with the branded
// AuthCard and a FIXED, non-leaking message.
export function ErrorBoundary() {
  const error = useRouteError();
  // We deliberately do NOT branch on error contents to avoid reflecting attacker-influenced
  // text. isRouteErrorResponse is read only to keep a future status hook honest.
  void (isRouteErrorResponse(error) ? error.status : 500);
  return <ErrorView />;
}
