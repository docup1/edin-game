import { useId, type InputHTMLAttributes } from 'react';

interface TextFieldProps extends InputHTMLAttributes<HTMLInputElement> {
  label: string;
}

export function TextField({ className = '', id, label, ...inputProps }: TextFieldProps) {
  const generatedId = useId();
  const inputId = id ?? generatedId;

  return (
    <label className="grid gap-2" htmlFor={inputId}>
      <span className="font-medium">{label}</span>
      <input
        {...inputProps}
        className={`min-h-11 w-full rounded-base border-2 border-border bg-secondary-background px-3 py-2 text-foreground placeholder:text-foreground/60 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring ${className}`}
        id={inputId}
      />
    </label>
  );
}
