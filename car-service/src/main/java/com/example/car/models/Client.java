package com.example.car.models;

import lombok.AllArgsConstructor;
import lombok.Data;
import lombok.NoArgsConstructor;

/**
 * DTO : vue partielle du client renvoyee par SERVICE-CLIENT.
 * Les noms de champs doivent correspondre exactement au JSON distant.
 */
@Data
@AllArgsConstructor
@NoArgsConstructor
public class Client {

    private Long id;

    private String nom;

    private Float age;
}
