/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: true,
  // Self-contained server bundle for the Docker image (see Dockerfile).
  output: "standalone",
  // Loaded from node_modules at runtime rather than bundled (pg has an optional native module).
  serverExternalPackages: ["pg", "web-push"],
};

export default nextConfig;
