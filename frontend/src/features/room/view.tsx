import { Link } from 'react-router';
import { AnimatePresence, motion } from 'motion/react';
import { useQuietMotion } from '../../core/motion';
import { RulesDialog } from '../../core/rules/RulesDialog';
import { Button } from '../../core/ui/Button';
import { Countdown } from './components/Countdown';
import type { useRoomController } from './controller';
export function RoomView(c: ReturnType<typeof useRoomController>) {
  const quiet = useQuietMotion();
  const free = c.seats - c.players.length;
  const canStart = c.players.length >= c.minPlayers;
  return (
    <div className="room-page">
      <header className="room-header">
        <div>
          <h1>{c.name}</h1>
          <p>
            Партия #{c.game.id} · {c.players.length}/{c.seats} игроков
          </p>
        </div>
        <div className="room-header-actions">
          <span className="room-connected">● Подключено</span>
          <Button variant="neutral" className="room-invite-desktop" onClick={c.copyInvite}>
            Копировать приглашение
          </Button>
          <button
            className="room-mobile-menu neo-button"
            onClick={() => c.setModal('info')}
            aria-label="Параметры партии"
          >
            ☰
          </button>
          <Link className="neo-button room-app-settings" to="/settings">
            Настройки
          </Link>
          <span className="avatar room-profile">В</span>
        </div>
      </header>
      <main className="room-content">
        <section className="room-participants">
          <div className="room-section-heading">
            <h2>Участники</h2>
            <span>{free ? `Свободных мест: ${free}` : 'Все места заняты'}</span>
          </div>
          <Button variant="neutral" className="room-invite-mobile" onClick={c.copyInvite}>
            Копировать приглашение
          </Button>
          {c.notice && <output className="room-notice">{c.notice}</output>}
          <div className="room-player-grid">
            {c.players.map((p) => (
              <motion.article
                layout={!quiet}
                initial={quiet ? false : { opacity: 0, scale: 0.94 }}
                animate={{ opacity: 1, scale: 1 }}
                key={p.id}
                className={`room-player ${p.host ? 'is-self' : ''}`}
              >
                <span className="avatar">{p.name[0]}</span>
                <strong>{p.name}</strong>
                <span className="room-role">{p.host ? 'Хост · Вы' : 'Участник'}</span>
                <span className="room-player-status">● Подключён</span>
              </motion.article>
            ))}
            {Array.from({ length: free }, (_, i) => (
              <motion.article
                layout={!quiet}
                initial={quiet ? false : { opacity: 0, scale: 0.94 }}
                animate={{ opacity: 1, scale: 1 }}
                key={`empty-${i}`}
                className="room-player empty"
              >
                <span className="avatar">+</span>
                <strong>Ожидаем игрока</strong>
                <span>Свободное место</span>
              </motion.article>
            ))}
          </div>
        </section>
        <aside className="room-sidebar">
          <div className="neo-panel room-settings">
            <h2>Параметры партии</h2>
            <dl>
              <div>
                <dt>Максимум игроков</dt>
                <dd>{c.seats}</dd>
              </div>
              <div>
                <dt>Защита паролем</dt>
                <dd>{c.protectedRoom ? 'Включена' : 'Отключена'}</dd>
              </div>
              <div>
                <dt>Участников</dt>
                <dd>
                  {c.players.length} из {c.seats}
                </dd>
              </div>
            </dl>
            <div className="notice">
              <strong>{canStart ? 'Всё готово к игре' : 'Ожидаем игроков'}</strong>
              <p>
                {canStart
                  ? 'Можно начать игру или пригласить других участников.'
                  : `Для начала игры нужно минимум ${c.minPlayers} игрока.`}
              </p>
            </div>
            <Button variant="neutral" onClick={c.openSettings}>
              Настройки партии
            </Button>
            <Button variant="neutral" onClick={() => c.setModal('rules')}>
              Правила игры
            </Button>
          </div>
          <p>Игру запускает хост. Настройки доступны до начала партии.</p>
        </aside>
      </main>
      <footer className="room-footer">
        <div>
          <Button disabled={!canStart} onClick={() => c.setModal('starting')}>
            Начать игру
          </Button>
          <Button variant="neutral" onClick={() => c.setModal('cancel')}>
            Отменить игру
          </Button>
        </div>
        <span>{canStart ? 'Все участники подключены.' : 'Ожидаем ещё игроков.'}</span>
      </footer>
      <AnimatePresence>
        {c.modal && c.modal !== 'rules' && c.modal !== 'starting' && (
          <motion.div
            key="modal"
            initial={quiet ? false : { opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={quiet ? { opacity: 0, transition: { duration: 0 } } : { opacity: 0 }}
            className="room-modal-backdrop"
            onClick={() => c.setModal(null)}
          >
            <motion.section
              initial={quiet ? false : { scale: 0.9, y: 25 }}
              animate={{ scale: 1, y: 0 }}
              exit={quiet ? {} : { scale: 0.9, y: 25 }}
              className="room-dialog neo-panel"
              role="dialog"
              aria-modal="true"
              aria-labelledby="room-dialog-title"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="room-dialog-heading">
                <h2 id="room-dialog-title">
                  {
                    (
                      {
                        settings: 'Настройки партии',
                        rules: 'Правила игры',
                        waiting: 'Ожидание игроков',
                        starting: 'Игра начинается',
                        cancel: 'Отменить игру?',
                        info: 'Параметры партии',
                      } as const
                    )[c.modal]
                  }
                </h2>
                <Button variant="neutral" onClick={() => c.setModal(null)} aria-label="Закрыть">
                  ×
                </Button>
              </div>
              {c.modal === 'settings' && (
                <form
                  className="room-form"
                  onSubmit={(e) => {
                    e.preventDefault();
                    c.saveSettings();
                  }}
                >
                  <label>
                    Название партии
                    <input
                      value={c.draftName}
                      maxLength={100}
                      required
                      onChange={(e) => c.setDraftName(e.target.value)}
                    />
                  </label>
                  <label>
                    Максимальное число игроков
                    <select
                      value={c.draftSeats}
                      onChange={(e) => c.setDraftSeats(Number(e.target.value))}
                    >
                      {Array.from(
                        { length: c.maxPlayers - c.minPlayers + 1 },
                        (_, i) => c.minPlayers + i,
                      ).map((n) => (
                        <option key={n} value={n} disabled={n < c.players.length}>
                          {n}
                        </option>
                      ))}
                    </select>
                  </label>
                  <p>
                    Занято мест: {c.players.length}. Максимум нельзя уменьшить ниже числа
                    участников.
                  </p>
                  <label className="room-checkbox">
                    <input
                      type="checkbox"
                      checked={c.draftProtected}
                      onChange={(e) => c.setDraftProtected(e.target.checked)}
                    />{' '}
                    Защитить паролем
                  </label>
                  {c.draftProtected && (
                    <label>
                      Новый пароль
                      <input
                        type="password"
                        value={c.password}
                        required={!c.protectedRoom}
                        onChange={(e) => c.setPassword(e.target.value)}
                        placeholder={c.protectedRoom ? 'Оставьте пустым, чтобы сохранить' : ''}
                      />
                    </label>
                  )}
                  <div className="room-dialog-actions">
                    <Button variant="neutral" onClick={() => c.setModal(null)}>
                      Отмена
                    </Button>
                    <Button type="submit">Сохранить</Button>
                  </div>
                </form>
              )}
              {c.modal === 'cancel' && (
                <>
                  <p>Партия будет отменена, а вы вернётесь к поиску игр.</p>
                  <div className="room-dialog-actions">
                    <Button variant="neutral" onClick={() => c.setModal(null)}>
                      Назад
                    </Button>
                    <Button onClick={c.cancelRoom}>Отменить игру</Button>
                  </div>
                </>
              )}
              {c.modal === 'waiting' && (
                <>
                  <p>
                    Участников: {c.players.length} из {c.seats}. Свободных мест: {free}.
                  </p>
                  <div className="room-dialog-actions">
                    <Button onClick={() => c.setModal(null)}>Понятно</Button>
                  </div>
                </>
              )}
              {c.modal === 'info' && (
                <>
                  <dl className="room-info-list">
                    <div>
                      <dt>Максимум игроков</dt>
                      <dd>{c.seats}</dd>
                    </div>
                    <div>
                      <dt>Защита паролем</dt>
                      <dd>{c.protectedRoom ? 'Включена' : 'Отключена'}</dd>
                    </div>
                    <div>
                      <dt>Участников</dt>
                      <dd>
                        {c.players.length} из {c.seats}
                      </dd>
                    </div>
                  </dl>
                  <div className="room-info-actions">
                    <Link className="neo-button" to="/settings">
                      Настройки приложения
                    </Link>
                    <Button variant="neutral" onClick={c.openSettings}>
                      Настройки партии
                    </Button>
                    <Button variant="neutral" onClick={() => c.setModal('rules')}>
                      Правила игры
                    </Button>
                    <Button variant="neutral" onClick={() => c.setModal('waiting')}>
                      Участники
                    </Button>
                  </div>
                </>
              )}
            </motion.section>
          </motion.div>
        )}
      </AnimatePresence>
      {c.modal === 'starting' && <Countdown onComplete={c.finishStarting} />}
      <RulesDialog open={c.modal === 'rules'} onClose={() => c.setModal(null)} />
    </div>
  );
}
