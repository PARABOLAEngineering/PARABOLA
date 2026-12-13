name: Feature Request
description: Propose a new astrological technique, UI improvement, or workflow
title: "[Feature]: "
labels: ["enhancement"]
body:
  - type: textarea
    id: summary
    attributes:
      label: Summary
      description: What capability or enhancement would you like to see?
    validations:
      required: true
  - type: textarea
    id: traditions
    attributes:
      label: Astrological / Astronomical Context
      description: Any historical references (Hellenistic, Jyotish/Sidereal, Medieval, Modern, Astronomical) or mathematical specifications.
  - type: textarea
    id: architecture
    attributes:
      label: Intent Bus / CLI Considerations (optional)
      description: Recall PARABOLA aims for full feature parity across Laminar One, Aphelion Intent Bus, CLI, and GUI.
