import { useState } from 'react';

export type ValidationState = 'empty' | 'checking' | 'valid' | 'invalid';

export function ValidationMark({ state, children }: { state: ValidationState; children: string }) {
  return <div className={'edin-validation edin-validation-' + state} aria-live="polite">
    <span className="edin-validation-icon" aria-hidden="true">
      {state === 'valid' ? <svg viewBox="0 0 24 24"><path d="m5 12 5 5 9-11" /></svg>
        : state === 'invalid' ? <svg viewBox="0 0 24 24"><path d="m7 7 10 10M17 7 7 17" /></svg>
        : state === 'checking' ? <span className="edin-validation-spinner" /> : <span className="edin-validation-dot" />}
    </span>
    <span>{children}</span>
  </div>;
}

export function AuthPasswordFields({ onValidityChange }: { onValidityChange?: (valid: boolean) => void }) {
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const length = password.length >= 8;
  const matches = confirm.length > 0 && password === confirm;
  function changePassword(value: string) {
    setPassword(value);
    onValidityChange?.(value.length >= 8 && !!confirm && value === confirm);
  }
  function changeConfirm(value: string) {
    setConfirm(value);
    onValidityChange?.(length && !!value && password === value);
  }
  return <>
    <label>Новый пароль<input type="password" name="password" autoComplete="new-password" required
      minLength={8} maxLength={1024} value={password} onChange={(e) => changePassword(e.target.value)} /></label>
    <label>Повторите пароль<input type="password" name="confirm" autoComplete="new-password" required
      maxLength={1024} value={confirm} onChange={(e) => changeConfirm(e.target.value)} /></label>
    <div className="edin-validation-list">
      <ValidationMark state={!password ? 'empty' : length ? 'valid' : 'invalid'}>Минимум 8 символов</ValidationMark>
      <ValidationMark state={!confirm ? 'empty' : matches ? 'valid' : 'invalid'}>Пароли совпадают</ValidationMark>
    </div>
  </>;
}
