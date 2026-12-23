import type { Preferences } from '../settings/preferences';
export const sections: { title: string; options: { key: keyof Preferences; label: string }[] }[] = [
  {
    title: 'Отображение',
    options: [
      { key: 'dark', label: 'Тёмная тема' },
      { key: 'backgrounds', label: 'Иллюстрации фонов' },
      { key: 'contrast', label: 'Высокая контрастность' },
    ],
  },
  { title: 'Анимации', options: [{ key: 'motion', label: 'Снижение анимаций' }] },
  {
    title: 'Доступность',
    options: [
      { key: 'largeButtons', label: 'Большие кнопки' },
      { key: 'largeText', label: 'Увеличить размер текста' },
      { key: 'focus', label: 'Подсветка фокуса' },
    ],
  },
];
