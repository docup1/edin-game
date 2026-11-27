import { Dialog } from '../ui/Dialog';
import { RulesContent } from './RulesContent';
export function RulesDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  return (
    <Dialog open={open} title="Правила игры" onClose={onClose} className="rules-dialog">
      <RulesContent />
      <button className="neo-button primary rules-done" onClick={onClose}>
        Понятно
      </button>
    </Dialog>
  );
}
