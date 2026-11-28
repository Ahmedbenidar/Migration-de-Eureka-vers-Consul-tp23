package com.example.car.models;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@AllArgsConstructor
@NoArgsConstructor
public class CarResponse {

    private Long id;

    private String brand;

    private String model;

    private String matricule;

    private Client client;

    /** Nom du service Consul qui a fourni le client, journalise dans la reponse. */
    private String sourceDiscovery;
}
