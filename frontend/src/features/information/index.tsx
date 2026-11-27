import { useInformationController } from './controller';
import { InformationView } from './view';
export function InformationFeature() {
  return <InformationView {...useInformationController()} />;
}
