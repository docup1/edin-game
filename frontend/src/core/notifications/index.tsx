import { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { AnimatePresence, motion } from 'motion/react';
import { useQuietMotion } from '../motion';
type ToastKind = 'info' | 'success' | 'warning' | 'error';
type Toast = { id: number; kind: ToastKind; message: string; expiresAt: number };
type Notify = (kind: ToastKind, message: string) => void;
const labels: Record<ToastKind, string> = {
  info: 'Информация',
  success: 'Успех',
  warning: 'Внимание',
  error: 'Ошибка',
};
const icons: Record<ToastKind, string> = { info: 'i', success: '✓', warning: '!', error: '!' };
const Context = createContext<Notify | null>(null);
export function NotificationsProvider({ children }: { children: ReactNode }) {
  const quiet = useQuietMotion();
  const [items, setItems] = useState<Toast[]>([]);
  const next = useRef(0);
  const remove = useCallback((id: number) => {
    setItems((current) => current.filter((item) => item.id !== id));
  }, []);
  const notify = useCallback<Notify>((kind, message) => {
    const id = ++next.current;
    const expiresAt = Date.now() + 4500;
    setItems((current) => [...current, { id, kind, message, expiresAt }].slice(-3));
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
                className={`toast toast-${item.kind}`}
                initial={quiet ? false : { opacity: 0, y: -12 }}
                animate={{ opacity: 1, y: 0 }}
                exit={quiet ? { opacity: 0, transition: { duration: 0 } } : { opacity: 0, y: -8 }}
              >
                <div role={item.kind === 'error' ? 'alert' : 'status'}>
                  <span className="toast-label">
                    <b aria-hidden="true">{icons[item.kind]}</b> {labels[item.kind]}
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
