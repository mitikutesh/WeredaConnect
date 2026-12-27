// Array.prototype.at exists in the Node that runs the tests (16.6 and later),
// but this project's tsconfig targets a lib that predates it. Declared here
// for the Lite specs so the shared tsconfig stays as it is.
interface Array<T> {
  at(index: number): T | undefined;
}
