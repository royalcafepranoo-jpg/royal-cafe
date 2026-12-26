import type { NextConfig } from "next";

const BACKEND_ORIGIN =
  process.env.NEXT_PUBLIC_BACKEND_ORIGIN?.replace(/\/$/, "") ?? "http://localhost:8000";

const nextConfig: NextConfig = {
  images: {
    unoptimized: true,
  },
  // Checked only when public/menu-photos has no such file, e.g. a photo so far
  // added to the backend alone.
  async rewrites() {
    return [{ source: "/menu-photos/:path*", destination: `${BACKEND_ORIGIN}/menu-photos/:path*` }];
  },
  async headers() {
    return [
      {
        source: "/(.*)",
        headers: [
          { key: "X-Content-Type-Options", value: "nosniff" },
          { key: "X-Frame-Options", value: "SAMEORIGIN" },
          { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
        ],
      },
    ];
  },
};

export default nextConfig;
