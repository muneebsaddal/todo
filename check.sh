#!/bin/sh
cd "$(dirname "$0")" && swiftc Shared/Todos.swift Check/main.swift -o /tmp/todo-check && /tmp/todo-check
