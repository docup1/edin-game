import type { ButtonHTMLAttributes } from 'react';
import { LoadingMark } from './Loading';

type ButtonVariant = 'main' | 'neutral';

interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: ButtonVariant;
  loading?: boolean;
}

const variantClasses: Record<ButtonVariant, string> = {
  main: 'bg-main text-main-foreground',
  neutral: 'bg-secondary-background text-foreground',
};

export function Button({
  className = '',
  type = 'button',
  variant = 'main',
  loading = false,
  children,
  ...props
}: ButtonProps) {
  return (
    <button
      className={`inline-flex min-h-11 items-center justify-center rounded-base border-2 border-border px-4 py-2 font-medium shadow-shadow transition-transform hover:translate-x-boxShadowX hover:translate-y-boxShadowY hover:shadow-none active:translate-x-boxShadowX active:translate-y-boxShadowY active:shadow-none focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring disabled:opacity-60 ${variantClasses[variant]} ${className}`}
      type={type}
      {...props}
    >{loading && <LoadingMark />}{children}</button>
  );
}
