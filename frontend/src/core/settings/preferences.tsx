import { createContext, useContext, useEffect, useState } from 'react';
import type { ReactNode } from 'react';
export type Preferences = {
  backgrounds: boolean;
  dark: boolean;
  contrast: boolean;
  motion: boolean;
  largeButtons: boolean;
  largeText: boolean;
  focus: boolean;
};
const defaults: Preferences = {
  backgrounds: true,
  dark: false,
  contrast: false,
  motion: false,
  largeButtons: false,
  largeText: false,
  focus: true,
};
const key = 'edin-game-preferences';
function load(): Preferences {
  try {
    const value = JSON.parse(localStorage.getItem(key) ?? '{}') as Record<string, unknown>;
    return Object.fromEntries(
      Object.entries(defaults).map(([k, v]) => [k, typeof value[k] === 'boolean' ? value[k] : v]),
    ) as Preferences;
  } catch {
    return defaults;
  }
}
const Context = createContext<{
  settings: Preferences;
  toggle: (key: keyof Preferences) => void;
} | null>(null);
export function PreferencesProvider({ children }: { children: ReactNode }) {
  const [settings, setSettings] = useState(load);
  useEffect(() => {
    const root = document.documentElement;
    root.toggleAttribute('data-world-off', !settings.backgrounds);
    Object.entries(settings).forEach(([name, value]) =>
      root.toggleAttribute(`data-pref-${name.toLowerCase()}`, value),
    );
    try {
      localStorage.setItem(key, JSON.stringify(settings));
    } catch {
      /* Preferences still work for this session. */
    }
  }, [settings]);
  return (
    <Context.Provider
      value={{ settings, toggle: (key) => setSettings((s) => ({ ...s, [key]: !s[key] })) }}
    >
      {children}
    </Context.Provider>
  );
}
export function usePreferences() {
  const context = useContext(Context);
  if (!context) throw new Error('PreferencesProvider отсутствует');
  return context;
}
