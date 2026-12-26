import type { Metadata } from "next";

import { FloatingCartBar } from "@/components/FloatingCartBar";
import { HeaderNav } from "@/components/HeaderNav";
import { StoreProvider } from "@/context/StoreContext";

// Bundled with the site, so builds do not depend on Google Fonts.
import "@fontsource-variable/manrope";
import "@fontsource-variable/playfair-display";

import "./globals.css";

export const metadata: Metadata = {
  title: "Royal Cafe and Restaurant",
  description:
    "Order pizzas, pasta, tacos, shakes and mojitos from Royal Cafe and Restaurant for dine-in, takeaway or home delivery.",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body className="font-sans antialiased">
        <StoreProvider>
          <div className="flex min-h-screen flex-col">
            <HeaderNav />
            <main className="flex-1 pb-24 md:pb-12">{children}</main>
            <FloatingCartBar />
          </div>
        </StoreProvider>
      </body>
    </html>
  );
}
