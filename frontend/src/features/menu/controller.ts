import { useState } from 'react';
export function useMenuController() {
  const [panel, setPanel] = useState<'info' | 'settings' | null>(null);
  return { panel, setPanel };
}
