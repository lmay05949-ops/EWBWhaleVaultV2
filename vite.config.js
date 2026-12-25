import {readFileSync} from 'node:fs';

const compiledPayload = readFileSync(new URL('./unsigned-review.json', import.meta.url));

export default {
  base: './',
  build: {
    rollupOptions: {
      input: {sign: new URL('./sign.html', import.meta.url).pathname}
    }
  },
  plugins: [{
    name: 'include-pinned-deployment-payload',
    generateBundle() {
      this.emitFile({
        type: 'asset',
        fileName: 'unsigned-review.json',
        source: compiledPayload
      });
    }
  }]
};
