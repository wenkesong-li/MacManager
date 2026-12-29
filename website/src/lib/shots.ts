import demo from '../../../assets/demo.png';
import environment from '../../../assets/environment.png';
import builds from '../../../assets/ai-builds.png';
import capture from '../../../assets/capture.png';
import awake from '../../../assets/awake.png';

import viewer from '../../../assets/viewer-edit.png';
import finder from '../../../assets/finder.png';
import actions from '../../../assets/right-click.png';

const pictures = { demo, environment, builds, capture, awake, viewer, finder, actions };
export type Shot = keyof typeof pictures;

export function shot(name: Shot) {
  return pictures[name];
}
