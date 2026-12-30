{-# OPTIONS --guardedness #-}

module Main where

open import IO using (Main; run; putStrLn)

main : Main
main = run (putStrLn "Hello, World!")
