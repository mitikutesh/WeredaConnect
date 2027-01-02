import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "./index.css";
import App from "./App.tsx";
import { isLite } from "./lib/lite";

// The tab names the edition too (index.html carries the full admin's title).
if (isLite()) {
  document.title = "WeredaConnect Lite Admin";
}

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
