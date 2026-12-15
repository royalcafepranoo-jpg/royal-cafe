import type { Metadata } from "next";
import { Manrope, Playfair_Display } from "next/font/google";

import { FloatingCartBar } from "@/components/FloatingCartBar";
import { HeaderNav } from "@/components/HeaderNav";
import { StoreProvider } from "@/context/StoreContext";

import "./globals.css";

const displayFont = Playfair_Display({
  subsets: ["latin"],
  weight: ["500", "600", "700", "800"],
  variable: "--font-display",
});

const sansFont = Manrope({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700"],
  variable: "--font-sans",
});

export const metadata: Metadata = {
  title: "Royal Cafe and Restaurant",
  description:
    "Order pizzas, pasta, tacos, shakes and mojitos from Royal Cafe and Restaurant for dine-in, takeaway or home delivery.",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${displayFont.variable} ${sansFont.variable}`}>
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
