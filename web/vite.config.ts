import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// relative base, so the build works on GitHub Pages under /even/ or at any other path
export default defineConfig({
  base: './',
  plugins: [react()],
  build: {
    chunkSizeWarningLimit: 1200,
    rolldownOptions: {
      output: {
        // the map engine changes rarely; keep it in its own long-cached file
        codeSplitting: { groups: [{ name: 'maplibre', test: /node_modules[\\/]maplibre-gl/ }] },
      },
    },
  },
})
