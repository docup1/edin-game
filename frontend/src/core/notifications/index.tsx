import { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { AnimatePresence, motion } from 'motion/react';
import { useQuietMotion } from '../motion';
type Toast = { id: number; message: string; expiresAt: number };
type Notify = (message: string) => void;
const Context = createContext<Notify | null>(null);
export function NotificationsProvider({ children }: { children: ReactNode }) {
  const quiet = useQuietMotion();
  const [items, setItems] = useState<Toast[]>([]);
  const next = useRef(0);
  const remove = useCallback((id: number) => {
    setItems((current) => current.filter((item) => item.id !== id));
  }, []);
  const notify = useCallback<Notify>((message) => {
    const id = ++next.current;
    const expiresAt = Date.now() + 4500;
    setItems((current) => [...current, { id, message, expiresAt }].slice(-3));
  }, []);
  useEffect(() => {
    const timers = items.map((item) =>
      window.setTimeout(() => remove(item.id), Math.max(0, item.expiresAt - Date.now())),
    );
    return () => timers.forEach(clearTimeout);
  }, [items, remove]);
  return (
    <Context.Provider value={notify}>
      {children}
      {createPortal(
        <div className="toast-stack" aria-label="Уведомления">
          <AnimatePresence initial={false}>
            {items.map((item) => (
              <motion.div
                layout={!quiet}
                key={item.id}
                className="toast toast-error"
                initial={quiet ? false : { opacity: 0, y: -12 }}
                animate={{ opacity: 1, y: 0 }}
                exit={quiet ? { opacity: 0, transition: { duration: 0 } } : { opacity: 0, y: -8 }}
              >
                <div role="alert">
                  <span className="toast-label">
                    <b aria-hidden="true">!</b> Ошибка
                  </span>
                  <p>{item.message}</p>
                </div>
                <button
                  type="button"
                  aria-label="Закрыть уведомление"
                  onClick={() => remove(item.id)}
                >
                  ×
                </button>
              </motion.div>
            ))}
          </AnimatePresence>
        </div>,
        document.body,
      )}
    </Context.Provider>
  );
}
export function useNotifications() {
  const notify = useContext(Context);
  if (!notify) throw new Error('NotificationsProvider отсутствует');
  return notify;
}
