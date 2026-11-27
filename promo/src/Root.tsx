import React from 'react';
import {Composition} from 'remotion';
import {Ad} from './Ad';
import {DURATION, FPS} from './script';

export const Root: React.FC = () => (
  <Composition id="UltraW" component={Ad} durationInFrames={DURATION} fps={FPS} width={1920} height={1080} />
);
