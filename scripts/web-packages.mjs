// The web app's installed RelayMark package lives outside assets/, where a bundler
// finds no node_modules. Give its imports the web's one copy of each package.
import { sep } from 'node:path';

export const webPackages = assets => ({
  name: 'web-packages',
  setup(build) {
    build.onResolve({ filter: /^(@[^/]+\/)?[a-z][^:]*$/ }, ({ path, importer }) =>
      importer.includes(`${sep}relay_mark_elixir${sep}`) ? { path: Bun.resolveSync(path, assets) } : undefined);
  }
});
