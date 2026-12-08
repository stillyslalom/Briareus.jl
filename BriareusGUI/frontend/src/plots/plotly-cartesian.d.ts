// The cartesian Plotly bundle (line and heat-map traces) exposes the same API as the full
// library, so it reuses the types from `@types/plotly.js`.
declare module "plotly.js-cartesian-dist-min" {
  import * as Plotly from "plotly.js";
  export default Plotly;
}
