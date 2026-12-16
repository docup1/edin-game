import { appEnv } from '../config/env';

export interface ApiErrorPayload {
  error?: string;
  message?: string;
}

export class ApiError extends Error {
  readonly status: number;
  readonly code?: string;

  constructor(message: string, status: number, code?: string) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
  }
}

export interface ApiRequestOptions extends Omit<RequestInit, 'body'> {
  body?: unknown;
}

type ApiMethodOptions = Omit<ApiRequestOptions, 'method' | 'body'>;

function resolveUrl(path: string): string {
  if (/^https?:\/\//i.test(path)) {
    return path;
  }

  const normalizedPath = path.startsWith('/') ? path : `/${path}`;
  return `${appEnv.apiBaseUrl}${normalizedPath}`;
}

function isApiErrorPayload(value: unknown): value is ApiErrorPayload {
  return typeof value === 'object' && value !== null;
}

let sessionCheck: Promise<void> | undefined;

export function recoverExpiredSession() {
  sessionCheck ??= fetch('/auth/whoami', {
    headers: { Accept: 'application/json' },
    redirect: 'manual',
    cache: 'no-store',
  })
    .then((response) => {
      if (response.status === 401 || response.type === 'opaqueredirect') window.location.reload();
    })
    .catch(() => {
      // A network outage is handled by EventSource's reconnect.
    })
    .finally(() => {
      sessionCheck = undefined;
    });
  return sessionCheck;
}

async function request<TResponse>(
  path: string,
  options: ApiRequestOptions = {},
): Promise<TResponse> {
  const { body, ...requestOptions } = options;
  const headers = new Headers(requestOptions.headers);
  headers.set('Accept', 'application/json');

  if (body !== undefined) {
    headers.set('Content-Type', 'application/json');
  }

  const url = resolveUrl(path);
  const sameOriginApi =
    path.startsWith('/api/') &&
    new URL(url, window.location.origin).origin === window.location.origin;
  const response = await fetch(url, {
    ...requestOptions,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
    credentials: 'include',
    redirect: sameOriginApi ? 'manual' : requestOptions.redirect,
  });

  if (sameOriginApi && (response.type === 'opaqueredirect' || response.status === 401)) {
    window.location.reload();
    throw new ApiError('Сессия истекла. Переходим ко входу…', 401);
  }

  const responseText = await response.text();
  let payload: unknown;

  if (responseText) {
    try {
      payload = JSON.parse(responseText) as unknown;
    } catch {
      if (response.ok) {
        throw new Error('Сервер вернул ответ в неизвестном формате.');
      }
    }
  }

  if (!response.ok) {
    const errorPayload = isApiErrorPayload(payload) ? payload : undefined;
    throw new ApiError(
      errorPayload?.message ?? `Ошибка запроса (${response.status}).`,
      response.status,
      errorPayload?.error,
    );
  }

  return payload as TResponse;
}

export const apiClient = {
  request,

  get<TResponse>(path: string, options?: ApiMethodOptions) {
    return request<TResponse>(path, { ...options, method: 'GET' });
  },

  post<TResponse, TBody = unknown>(path: string, body?: TBody, options?: ApiMethodOptions) {
    return request<TResponse>(path, { ...options, method: 'POST', body });
  },

  patch<TResponse, TBody = unknown>(path: string, body?: TBody, options?: ApiMethodOptions) {
    return request<TResponse>(path, { ...options, method: 'PATCH', body });
  },

  delete<TResponse = void>(path: string, options?: ApiMethodOptions) {
    return request<TResponse>(path, { ...options, method: 'DELETE' });
  },
};
