export type Mechanic = {
  code: string;
  icon: string;
  name: string;
  rule: string;
  example: string;
};
export const mechanics: Mechanic[];
export const mechanicsByCode: Map<string, Mechanic>;
export function getMechanic(code: string): Mechanic | undefined;
