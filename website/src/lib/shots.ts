import demo from '../../../assets/demo.png';
import environment from '../../../assets/environment.png';
import builds from '../../../assets/ai-builds.png';
import capture from '../../../assets/capture.png';
import awake from '../../../assets/awake.png';

const pictures = { demo, environment, builds, capture, awake };
export type Shot = keyof typeof pictures;

export function shot(name: Shot) {
  return pictures[name];
}
